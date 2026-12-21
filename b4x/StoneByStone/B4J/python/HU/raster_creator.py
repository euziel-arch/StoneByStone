from dataclasses import dataclass
from pathlib import Path
from typing import Tuple, List, Optional

import geopandas
import numpy as np
import rasterio
import shapely
import wquantiles
from geopandas.geodataframe import GeoDataFrame
from matplotlib import pyplot as plt
from numpy import ndarray
from pandas import Series
from rasterio.features import rasterize
from rasterio.transform import from_origin
from shapely import Polygon, STRtree, Point, box


class RasterCreator:
    """
   Creates moving-window raster layers from stone-level measurements.
   """
    centers: Optional[GeoDataFrame] = None
    windows: Optional[ndarray] = None
    boxes: Optional[list] = None
    min_stones_window = 0.0
    min_stones_core_skip = 0.0
    def __init__(self, all_stones: GeoDataFrame):
        # Store stones and convert area from m² to cm².
        self.all_stones = all_stones
        self.all_stones["area"] *= 10000

    def gaussian_kernel(self, d: ndarray, h: float):
        """Return Gaussian distance weights."""
        if h == 0: return np.where(d == 0, 1, 0)
        return np.exp(-0.5 * (d / h) ** 2)

    def nw_estimate(self, distances, areas: Series, h: float):
        """Compute weighted statistics for a single analysis window."""
        weights = self.gaussian_kernel(np.asarray(distances), h) * np.asarray(areas)
        res = {f"q{int(q * 100)}": wquantiles.quantile(areas, weights, q) for q in [0.50]}
        return res

    @dataclass(slots=True, frozen=True)
    class AggThresholds:
        min_stones_per_meter_core_to_skip: float
        min_stones_per_meter_core_to_smooth: float
        min_stones_per_meter_window_to_skip: float

        def __repr__(self):
            return f"minimums: core_skip: {self.min_stones_per_meter_core_to_skip}, core_smooth: {self.min_stones_per_meter_core_to_smooth}, window_to_skip: {self.min_stones_per_meter_window_to_skip}"

    def process_site(self, site_polygons: GeoDataFrame, window_size, minimums, core, gaussian_h) -> List[dict]:
        """
           Compute moving-window statistics across a site, for single window size.
           Returns one result per valid analysis window.
           """
        self.min_stones_window = window_size ** 2 * minimums.min_stones_per_meter_window_to_skip
        self.min_stones_core_skip = core ** 2 * minimums.min_stones_per_meter_core_to_skip
        bounds = site_polygons.total_bounds
        half_window_size = window_size / 2
        xs = np.arange(bounds[0], bounds[2], core)
        ys = np.arange(bounds[1], bounds[3], core)
        boundary = site_polygons.union_all()
        grid_x, grid_y = np.meshgrid(xs, ys)
        center_points = [Point(x, y) for x, y in zip(grid_x.ravel(), grid_y.ravel())]
        windows = [shapely.geometry.box(p.x - half_window_size, p.y - half_window_size, p.x + half_window_size,
                                        p.y + half_window_size)
                   for p in center_points]
        windows_df = geopandas.GeoDataFrame(data={"geometry": windows}, crs=self.all_stones.crs)
        g = geopandas.overlay(windows_df, geopandas.GeoDataFrame(data={"geometry": [boundary]}, crs=self.all_stones.crs),
                              how="intersection")
        g = g[g.area >= 0.75 * window_size ** 2]
        center_points = g.geometry.centroid
        self.windows = np.array([shapely.geometry.box(p.x - half_window_size, p.y - half_window_size, p.x + half_window_size,
                                                 p.y + half_window_size) for p in center_points])
        self.centers = geopandas.GeoDataFrame(crs=self.all_stones.crs,
                                         data={"geometry": center_points})
        self.boxes = [shapely.geometry.box(p.x - core / 2, p.y - core / 2, p.x + core / 2, p.y + core / 2)
                 for p in center_points]

        stones_and_polygons = site_polygons.sindex.query(self.all_stones.geometry, predicate="within")
        centers_in_polygons = site_polygons.sindex.query(self.centers.geometry, predicate="within")
        rows = list(site_polygons.itertuples())
        windows_res = []
        for row in rows:
            pix = row.Index
            poly_stones = self.all_stones.iloc[stones_and_polygons[0, stones_and_polygons[1] == pix]]
            centers_ix = centers_in_polygons[0, centers_in_polygons[1] == pix]
            poly_windows = self.windows[centers_ix]
            windows_res.extend(self.process_polygon(centers_ix, poly_stones, poly_windows, gaussian_h, core))
        return windows_res


    def process_polygon(self, centers_ix, poly_stones, poly_windows: list[Polygon], gaussian_h, core: float) -> List[dict]:
        """
           Compute moving-window statistics for a single polygon.
           """
        out = []
        tree = STRtree(poly_stones.geometry.values)
        query_idx, stone_idx = tree.query(poly_windows)
        q = np.asarray(query_idx)
        s = np.asarray(stone_idx)
        order = np.argsort(q)
        q_sorted = q[order]
        s_sorted = s[order]

        def handle_window(center_ix: int, stones_ix: List[int]):
            window_stones = poly_stones.iloc[stones_ix]
            p = self.centers.iloc[center_ix]
            dists = window_stones.distance(p.geometry)
            mask = dists < core / 2
            mask_sum = mask.sum()
            if len(dists) < self.min_stones_window or mask_sum < self.min_stones_core_skip:
                return
            dists[mask] = 0
            map = self.nw_estimate(dists, window_stones["area"], gaussian_h)
            map["geometry"] = self.boxes[center_ix]
            out.append(map)

        current_q = -1
        current_stones = []
        for q, s in zip(q_sorted, s_sorted):
            if q != current_q:
                if current_q != -1:
                    handle_window(centers_ix[current_q], current_stones)
                current_q = q
                current_stones = []
            current_stones.append(s)
        if current_q != -1:
            handle_window(centers_ix[current_q], current_stones)
        return out

    def raster_tiles(self, multi_tiles: List[GeoDataFrame], tiles_prefix: List[str], stride: float, suffix: str,
                     fields: List[str], target_file: Path):
        """
       Rasterize window statistics into a multi-band GeoTIFF.
       """
        print("raster_tiles")
        nodata = -9999
        first_site_tiles = multi_tiles[0]
        minx, miny, maxx, maxy = first_site_tiles.total_bounds
        width = int((maxx - minx) / stride)
        height = int((maxy - miny) / stride)
        transform = from_origin(minx, maxy, stride, stride)
        rasters = []
        raster_fields = []
        for tiles, prefix in zip(multi_tiles, tiles_prefix):
            print(f"raster: {prefix}")
            for field in fields:
                shapes = [(geom, value) for geom, value in zip(tiles.geometry, tiles[field])]
                raster_fields.append(f"{prefix}_{field}")
                rasters.append(rasterize(
                    shapes,
                    out_shape=(height, width),
                    transform=transform,
                    fill=nodata,
                    dtype='int16'
                ))
        print(f"creating raster: {target_file}")
        with rasterio.open(
                target_file,
                "w",
                driver="GTiff",
                height=height,
                width=width,
                count=len(rasters),
                dtype=rasters[0].dtype,
                crs=multi_tiles[0].crs,
                transform=transform,
                nodata=nodata,
        ) as dst:
            for i, raster in enumerate(rasters):
                dst.write(raster, 1 + i)
            for i, desc in enumerate(raster_fields):
                dst.set_band_description(i + 1, desc)
        with rasterio.open(target_file) as src:
            arr = src.read(masked=True)
        plt.figure(figsize=(20, 20))
        plt.imshow(arr[0], cmap="viridis")
        plt.colorbar()
        plt.tight_layout()
        plt.show()

    def create_rasters(self, windows: List[int], core_size_m: float, output_file: Path):
        """
        Generate rasters for the requested moving-window sizes, using default settings.
        """
        multi_tiles = []
        xmin, ymin, xmax, ymax = self.all_stones.total_bounds
        bounds_gdf = geopandas.GeoDataFrame(geometry=[box(xmin, ymin, xmax, ymax)], crs=self.all_stones.crs)
        band_prefixes = []
        minimums = RasterCreator.AggThresholds(min_stones_per_meter_core_to_skip=0, min_stones_per_meter_core_to_smooth=1000, min_stones_per_meter_window_to_skip=0.5)
        for window_size in windows:
            print(f"window_size: {window_size}")
            gaussian_h = window_size / 2
            result = self.process_site(bounds_gdf, window_size, minimums, core_size_m, gaussian_h)
            band_prefixes.append(f"w{window_size}")
            multi_tiles.append(geopandas.GeoDataFrame(result, crs=self.all_stones.crs))
        self.raster_tiles(multi_tiles, band_prefixes, core_size_m,f"_{core_size_m}", ["q50"], output_file)

