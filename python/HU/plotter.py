from typing import Sequence, Tuple, Union

import torch
from PIL import ImageDraw, Image
from geopandas import GeoDataFrame, GeoSeries
from matplotlib import pyplot as plt
from matplotlib.axes import Axes
from matplotlib.axis import Axis
from numpy import ndarray
from shapely.geometry.multipolygon import MultiPolygon
from shapely.geometry.polygon import Polygon
from torch import Tensor
from torchvision.transforms.v2 import functional
from torchvision.utils import draw_segmentation_masks

from HU.dataset import HUDataset
from HU.model_manager import InferenceResults, TileData

def _draw_polygons(image, polygons:Sequence[Polygon|MultiPolygon],):
    """Draws one or more polygons"""
    original_dtype = image.dtype
    if original_dtype.is_floating_point:
        image = functional.to_dtype(image, dtype=torch.uint8, scale=True)
    img_to_draw = functional.to_pil_image(image)

    flatten_polygons = []
    for poly in polygons:
        if type(poly) is Polygon:
            flatten_polygons.append(poly)
        elif type(poly) is MultiPolygon:
            flatten_polygons.extend(poly.geoms)
    overlay = Image.new("RGBA", img_to_draw.size, (255, 255, 255, 0))
    draw = ImageDraw.Draw(overlay)
    for poly in flatten_polygons:
        points = [point for point in poly.exterior.coords]
        draw.polygon(points, width=2, outline=None, fill=(255, 0, 0, 128))
        # for p in points:
        #     draw.circle((int(p[0]), int(p[1])), fill="red", radius=1)
        # draw.ellipse((cx-3, cy-3, cx+3, cy+3), fill="red", outline="black")
    img_to_draw = img_to_draw.convert("RGBA")
    img_to_draw = Image.alpha_composite(img_to_draw, overlay)
    out = functional.pil_to_tensor(img_to_draw)
    if original_dtype.is_floating_point:
        out = functional.to_dtype(out, dtype=original_dtype, scale=True)
    return out

def _img_from_tile(tile: TileData) -> Tensor:
    """Draws the TileData with the (ground) image and the masks if available    """
    img = functional.to_image(tile.img)
    img = functional.to_dtype(img, torch.uint8, scale=True)
    if tile.masks is not None and tile.masks.shape[0] > 0:
        colors = ["green" for _ in tile.masks]
        img = draw_segmentation_masks(img, tile.masks.to(torch.bool), colors=colors, alpha=.50)
    return img

def plot(data:Union[InferenceResults, GeoDataFrame, HUDataset], figsize:Tuple[int, int] = (10, 40), **kwargs):
    """Utility method to plot the results."""
    num_cols = 3
    if isinstance(data, GeoDataFrame) or isinstance(data, GeoSeries):
        data.plot(color='lightblue', edgecolor='black', figsize=figsize, **kwargs)
    else:
        if isinstance(data, HUDataset):
            num_rows = len(data) // num_cols + 1
        else:
            num_rows = len(data.gt_data) // num_cols + 1
        axs: ndarray[Axis]
        _, axs = plt.subplots(nrows=num_rows, ncols=num_cols, squeeze=False, figsize=figsize)
        if isinstance(data, HUDataset):
            # noinspection PyTypeChecker
            for ix, tile in enumerate(data):
                col = ix % num_cols
                row = ix // num_cols
                img = _img_from_tile(tile)
                ax: Axis = axs[row, col]
                ax.imshow(img.permute(1, 2, 0).to("cpu").numpy())
        else:
            inference_results: InferenceResults = data
            ix = 0
            for tile in inference_results.gt_data:
                col = ix % num_cols
                row = ix // num_cols
                img = _img_from_tile(tile)
                if inference_results.polygons is not None:
                    relevant_mask = inference_results.polygons.within(tile.as_polygon())
                    polygons = inference_results.polygons[relevant_mask]
                    polygons = [tile.convert_world_polygon_to_screen_polygon(p) for p in polygons.geometry]
                    img = _draw_polygons(img, polygons=polygons)
                ax:Axes = axs[row, col]
                ax.set_title(tile.name)
                ax.imshow(img.permute(1, 2, 0).to("cpu").numpy())
                ix += 1

        for ax in axs.flatten():
            ax.axis("off")
    plt.tight_layout()
    plt.show()