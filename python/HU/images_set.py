import argparse
import json
import math
import shutil
from dataclasses import dataclass, field, asdict
from pathlib import Path
from typing import Optional

import PIL
import PIL.Image
import numpy as np
import rasterio
from PIL import ImageOps, Image
from geopandas import GeoDataFrame
from rasterio.transform import from_origin, from_bounds
from shapely import Point
from tqdm import tqdm

from HU.config import config, TilesParams, ModelType


class ImagesSetManager:
    distance_shift: float = 1.0
    tiff_target_scale: float = 0.005

    def __init__(self, input_folder: Path, wall_points: GeoDataFrame, scale_bar_cm: float, model: ModelType, custom_tile_scale: float):
        """
           Initialize the wall image processor.

           Parameters
           ----------
           input_folder : Path
               Input project folder containing the images folder. The tiffs and tiles will be created in this path.
           wall_points : GeoDataFrame
               Wall set data.
           scale_bar_cm : float
               Scale bar length in centimeters.
           model : ModelType
               Detection model configuration (usually VERTICAL).
           """
        self.images = []
        self.tiffs_folder = Path(input_folder, "tiffs")
        self.scale_bar_cm = scale_bar_cm
        self.stones_folder = Path(input_folder, model.tiles_folder)
        self.tile_target_scale = custom_tile_scale
        print("target scale:", self.tile_target_scale)
        if not "quality" in wall_points.columns:
            wall_points["quality"] = ""
        if not "w_width" in wall_points.columns:
            wall_points["w_width"] = 0
        self.wall_points = wall_points

        image_folder = Path(input_folder, "images")
        if not image_folder.exists():
            raise FileNotFoundError(f"Images folder does not exist: {image_folder}")
        config.create_folder_and_delete(self.tiffs_folder, overwrite=True)
        config.create_folder_and_delete(self.stones_folder, overwrite=True)
        self.tile_size = model.tile_size
        self.tile_stride = model.stride
        if self.distance_shift > 0:
            dx = self.distance_shift * np.sin(np.deg2rad(wall_points.direction))
            dy = self.distance_shift * np.cos(np.deg2rad(wall_points.direction))
            for ix, x, y in zip(wall_points.index, dx, dy):
                p: Point = wall_points.loc[ix, "geometry"]
                wall_points.loc[ix, "geometry"] = Point(p.x - x, p.y - y)


        def load_image(image_name: str, n_pixels: float):
            p = Path(image_folder, image_name)
            if p.exists():
                with PIL.Image.open(p) as img:
                    source_m_per_pix = scale_bar_cm / 100 / n_pixels
                    scale = self.tiff_target_scale / source_m_per_pix
                    tiff_img = img.resize((int(img.width / scale), int(img.height / scale)))
                    scale = self.tile_target_scale / source_m_per_pix
                    tile_img = img.resize((int(img.width / scale), int(img.height / scale)))
                    return tiff_img, tile_img
            return None, None
        print("loading images")
        for row in tqdm(wall_points.itertuples(), total=len(self.wall_points)):
            tiff_image, tile_img = load_image(row.image, row.n_pixels if row.n_pixels != 0 else row.n_pix_calc)
            wall_points.loc[row.Index, "tiff_image"] = tiff_image
            wall_points.loc[row.Index, "tile_image"] = tile_img


    def create_tiles(self) -> None:
        """
        Creates the scaled tiles that will be later digitized.
        """
        min_x = self.wall_points.total_bounds[0] - 5
        max_y = self.wall_points.total_bounds[3] + 5
        tiles_params = TilesParams()
        tiles_params.crs = self.wall_points.crs.to_string()
        tiles_params.target_scale = self.tile_target_scale
        tiles_params.tile_width = tiles_params.tile_height = self.tile_size
        tiles_params.stride_x = tiles_params.stride_y = self.tile_stride
        tiles_params.top_left_utm_x = min_x
        tiles_params.top_left_utm_y = max_y
        tiles_params.image_set = True
        tile_json = Path(self.stones_folder, "tile.json")

        print("creating tiles")
        for row in tqdm(self.wall_points.itertuples(), total=len(self.wall_points)):
            img: PIL.Image = row.tile_image
            if img is None:
                continue
            arr = np.array(img)
            white = (arr == 255).all(axis=2)
            arr[white] = (0, 0, 0)
            img = Image.fromarray(arr)
            if img.width >= self.tile_size or img.height >= self.tile_size:
                print(f"croping image: {row.image}")
                cx = img.width / 2
                cy = img.height / 2
                r = self.tile_size / 2
                img = img.crop((cx - r, cy - r, cx + r, cy + r))
            w = int((self.tile_size - img.width) / 2)
            h = int((self.tile_size - img.height) / 2)
            img = ImageOps.expand(img, border=(w, h, w, h), fill="black")
            tile_min_x = row.geometry.centroid.x - img.width / 2 * self.tile_target_scale
            tile_max_y = row.geometry.centroid.y + img.height / 2 * self.tile_target_scale
            tile_ix = (tile_min_x - min_x) / self.tile_target_scale / self.tile_stride
            tile_iy = (max_y - tile_max_y) / self.tile_target_scale / self.tile_stride
            t = f"tile_{tile_ix:f}_{tile_iy:f}.jpg"
            tiles_params.images_meta[t] = {"name": row.image, "rotation": row.direction, "center_x": row.geometry.centroid.x,
                                           "center_y": row.geometry.centroid.y, "m_quality": row.quality, "w_width": row.w_width}
            img.save(Path(self.stones_folder, t), "JPEG")

        with open(tile_json, "w") as f:
            json.dump([asdict(tiles_params)], f)


    def create_tiffs(self) -> None:
        """
        Create the georeferenced tiff images.
        """
        print("creating tiffs")
        for row in tqdm(self.wall_points.itertuples(), total=len(self.wall_points)):
            img = row.tiff_image
            if img is None:
                continue
            nodata = 254
            img = ImageOps.expand(img, border=10, fill="black").rotate(-row.direction, expand=True, fillcolor=(nodata, nodata, nodata))
            g = row.geometry
            west = row.geometry.centroid.x - img.width / 2 * self.tiff_target_scale
            north = row.geometry.centroid.y + img.height / 2 * self.tiff_target_scale
            arr = np.array(img)
            transform = from_origin(west, north, self.tiff_target_scale, self.tiff_target_scale)
            with rasterio.open(
                Path(self.tiffs_folder, f"{row.image}.tif"),
                "w",
                driver="GTiff",
                height=img.height,
                width=img.width,
                count=3,
                dtype=arr.dtype,
                crs=self.wall_points.crs,
                transform=transform,
                nodata=nodata,
            ) as dst:
                dst.write(arr[:, :, 0], 1)
                dst.write(arr[:, :, 1], 2)
                dst.write(arr[:, :, 2], 3)

    @classmethod
    def img_to_tif(cls, args: argparse.Namespace, loaded_img: Optional[Image] = None):
        if not args.crs:
            raise Exception("crs is missing")
        if len(args.img_spec) != 4:
            raise Exception("img_spec should be 4 elements: scale (meters), scale (pixels), left coordinate, top coordinate")
        img_file: Path = args.input
        if not img_file.is_file() and loaded_img is None:
            raise Exception(f"{img_file} is not a file")
        target_file = img_file.with_suffix(".tif")
        import main
        if not main.overwrite_or_create_file(target_file, args):
            return
        meters_per_pixel = args.img_spec[0] / args.img_spec[1]
        if meters_per_pixel > 0.1:
            raise Exception(f"{meters_per_pixel} is too big. Check img_spec")
        Image.MAX_IMAGE_PIXELS = None
        img = np.array(Image.open(img_file) if loaded_img is None else loaded_img)
        if img.ndim == 2:
            img = img[:, :, np.newaxis]
        w = img.shape[1]
        h = img.shape[0]
        left = args.img_spec[2]
        top = args.img_spec[3]
        bounds = (left, top, left + meters_per_pixel * w, top - meters_per_pixel * h)
        transform = from_origin(left, top, meters_per_pixel, meters_per_pixel)
        profile = {
            "driver": "GTiff",
            "height": h,
            "width": w,
            "count": img.shape[2],
            "dtype": img.dtype,
            "crs": args.crs,
            "transform": transform,
        }
        with rasterio.open(target_file, "w", **profile) as dst:
            dst.write(np.moveaxis(img, -1, 0))
        with open(target_file.with_suffix(".tfw"), "w") as f:
            f.write(f"{meters_per_pixel}\n0\n0\n{-meters_per_pixel}\n{left}\n{top}\n")

# if __name__ == "__main__":
#     import main
#     input_folder = Path("/home/erel/Downloads/sites/temp")
#     n_centimeters = 50
#     distance_shift = 1
#     tile_target_scale = main.ModelType.VERTICAL.detection_scale
#     # tile_target_scale = 0.002 #<---------------------- custom scale
#     tiff_target_scale = 0.5 / 100
#     gdf = GeoDataFrame.from_file(Path("/home/erel/Downloads/sites/temp/tower_wall_points.shp"))
#     if gdf.crs is None:
#         gdf.set_crs("EPSG:32636", inplace=True)
#     if not "quality" in gdf.columns:
#         gdf["quality"] = ""
#     if not "w_width" in gdf.columns:
#         gdf["w_width"] = 0.0
#     ism = ImagesSetManager(input_folder, gdf)
#     ism.create_tiles(gdf)
#     ism.create_tiffs(gdf)
