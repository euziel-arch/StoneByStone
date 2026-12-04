import json
import math
from dataclasses import asdict
from pathlib import Path
from typing import List

import shapely
from geopandas.geodataframe import GeoDataFrame
from tqdm import tqdm

from HU import dataset
from HU.config import config, TilesParams


def create_tiles(input_image, output_folder, overwrite: bool, multi_tiles_params: List[TilesParams], create_thumbnail: bool, zones: GeoDataFrame) -> None:
    import pyvips
    pyvips.cache_set_max(0)

    output_folder = Path(output_folder)
    if output_folder.exists() and any(output_folder.glob("*.jpg")):
        if overwrite:
            print("Deleting exising images.")
            for f in output_folder.glob("*.jpg"):
                f.unlink()
        else:
            print("Target folder must be empty. Add -f to overwrite. Skipping...")
            return
    output_folder.mkdir(exist_ok=True, parents=True)
    tiles_json = []
    orig_img = pyvips.Image.new_from_file(input_image, memory=True, access="random")
    for ix, params in enumerate(multi_tiles_params):
        params.tile_prefix = "tile" + str(ix)
        config.logger.info(f"Original image size: {orig_img.width}*{orig_img.height}, scale: {params.source_scale}m ({params.source_scale * 100}cm)")
        img = orig_img
        if params.target_scale != params.source_scale:
            img = img.resize(params.source_scale / params.target_scale)
            config.logger.info(f"Scaled image size: {img.width}*{img.height}, tile size: {params.tile_width}*{params.tile_height}, target scale: {params.target_scale}m ({params.target_scale * 100}cm)")

        n_tiles_x = math.ceil(img.width / params.stride_x)
        n_tiles_y = math.ceil(img.height / params.stride_y)
        props = asdict(params)
        props["n_tiles_x"] = n_tiles_x
        props["n_tiles_y"] = n_tiles_y
        props["bottom_right_utm_x"] = params.top_left_utm_x + img.width * params.target_scale
        props["bottom_right_utm_y"] = params.top_left_utm_y - img.height * params.target_scale
        props["full_image_width"] = img.width
        props["full_image_height"] = img.height
        if create_thumbnail:
            thumb = Path(output_folder.parent, Path(input_image).name).with_suffix(".jpg")
            img.thumbnail_image(2000).write_to_file(thumb)
            props["thumbnail"] = str(thumb)
        tiles_json.append(props)
        desc = f"cropping and saving {n_tiles_x}*{n_tiles_y} ({n_tiles_x * n_tiles_y}) tiles"
        for iy, y in enumerate(tqdm(range(0, img.height, params.stride_y), desc=desc)):
            for ix2, x in enumerate(range(0, img.width, params.stride_x)):
                twidth = min(params.tile_width, img.width - x)
                theight = min(params.tile_height, img.height - y)
                if zones is not None:
                    ux, uy, ux2, uy2 = dataset.HUDataset.calc_coordinates(params, ix2, iy)
                    box = shapely.box(ux, uy2, ux2, uy)
                    if not zones.geometry.intersects(box).any():
                        continue
                tile = img.crop(x, y, twidth, theight)
                if twidth < params.tile_width or theight < params.tile_height:
                    tile = tile.embed(0, 0, params.tile_width, params.tile_height, extend=pyvips.Extend.BACKGROUND)
                filename = Path(output_folder, f"{params.tile_prefix}_{ix2}_{iy}.jpg")
                tile.write_to_file(filename)


    with open(Path(output_folder, "tile.json"), "w") as f:
        json.dump(tiles_json, f)  # type: ignore
        print(f"Tiles properties: {tiles_json}")

