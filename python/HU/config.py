import json
import logging
import sys
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import List, Optional

import shapely
import torch
from shapely.geometry.polygon import Polygon






@dataclass(slots=True)
class TilesParams:
    """Defines the tiles configuration. The values are saved together with the tiles images.
    The top_left coordinates, crs and scales must be set. Usually from the TFW file. The target scale should match the scale that the model was trained on."""
    tile_width: int = 800
    tile_height: int = 800
    source_scale: float = 1
    target_scale: float = 1
    stride_x: int = 600
    stride_y: int = 600
    tile_prefix: str = "tile"
    margin_left_meters: float = 0.0
    margin_top_meters: float = 0.0
    margin_bottom_meters: float = 0.0
    margin_right_meters: float = 0.0
    top_left_utm_x: float = 0.0
    top_left_utm_y: float = 0.0
    bottom_right_utm_x: float = 0.0
    bottom_right_utm_y: float = 0.0
    n_tiles_x: int = 0
    n_tiles_y: int = 0
    crs: str = ""
    image_set: bool = False
    images_meta: dict  = field(default_factory=dict)
    thumbnail: str = ""

    @classmethod
    def from_file(cls, filepath) -> List["TilesParams"]:
        """Loads the settings from the JSON file created with tiles_splitter."""
        with open(filepath, "r") as f:
            json_data = json.load(f)
            return [TilesParams(**j) for j in json_data]

    def bounds_to_discard_detected_objects_screen_cord(self, tile_ix: int, tile_iy: int) -> Polygon:
        """Calculates the bounds of included shapes. Shapes that their center is outside these bounds will be detected in adjactent tiles.
        tiles_ix, tile_it - the tile indices.
        """
        if self.image_set:
            return shapely.box(0, 0, self.tile_width, self.tile_height)
        dx, dy = (self.tile_width - self.stride_x) / 2, (self.tile_height - self.stride_y) / 2
        xmin = dx if tile_ix > 0 else 0
        ymin = dy if tile_iy > 0 else 0
        xmax = self.tile_width - dx if tile_ix < self.n_tiles_x - 1 else self.tile_width
        ymax = self.tile_height - dy if tile_iy < self.n_tiles_y - 1 else self.tile_height
        return shapely.box(xmin=xmin, ymin=ymin, xmax=xmax, ymax=ymax)

class Config:
    models: dict[str, "ModelType"] = {}
    def __init__(self):
        self.device = "cuda" if torch.cuda.is_available() else "cpu"
        self.min_area_screen:float = 0.0
        self.min_area_meter:float = 0.0
        self.max_area_screen:float = sys.float_info.max
        self.max_area_meter:float = sys.float_info.max
        self.tiles_params:TilesParams = TilesParams()
        self.shape_id_column = "shape_id"
        self.logger = self.create_logger()
        self.models_folder = ""

    def create_logger(self) -> logging.Logger:
        logger = logging.getLogger("logger")
        logger.setLevel(logging.INFO)
        file_handler = logging.FileHandler('app.log')
        console_handler = logging.StreamHandler()
        formatter = logging.Formatter('%(asctime)s: %(message)s', datefmt='%H:%M:%S')
        file_handler.setFormatter(formatter)
        console_handler.setFormatter(formatter)
        logger.addHandler(file_handler)
        logger.addHandler(console_handler)
        return logger

    def print_device(self):
        print(f"device: {self.device}" + (". Running on CPU is significantly slower (x50) than GPU." if self.device == "cpu" else ""))

    def set_min_max_shape_area_cm2(self, min_area: float, max_area: float) -> None:
        """Sets the valid range of shapes, measured in cm^2. Shapes smaller or larger will be exluded."""
        self.logger.info(f"min area {min_area}, max area {max_area}, target scale {self.tiles_params.target_scale}m ({self.tiles_params.target_scale * 100}cm)")
        self.min_area_meter = min_area / 100 / 100
        self.max_area_meter = max_area / 100 / 100
        self.min_area_screen = self.min_area_meter / self.tiles_params.target_scale / self.tiles_params.target_scale
        self.max_area_screen = self.max_area_meter / self.tiles_params.target_scale / self.tiles_params.target_scale


    @staticmethod
    def create_folder_and_delete(folder: Path, overwrite: bool) -> bool:
        """returns False if folder exists, not empty and overwrite = False"""
        if folder.exists() and any(folder.glob("*")):
            if not overwrite:
                print("Target folder must be empty. Add -f to overwrite. Skipping...")
                return False
        folder.mkdir(parents=True, exist_ok=True)
        for f in folder.glob("*"):
            f.unlink()
        return True

class ModelType (Enum):
    WALLS = ("walls", "model/model_walls.pth", True, "wall_tiles", 0.00695 * 4, 800, 600, 0.7, 225, 1000000, 2, 0.4)
    STONE = ("stone", "model_top_30m.pth", False, "stone_tiles", 0.00695, 800, 600, 0.7, 225, 10000, 2, 0.4)
    VERTICAL = ("vertical", "model/model_vertical.pth", False, "vertical_tiles", 0.003, 1200, 1000, 0.3, 200, 4000, 0, 0.4)
    PAPER = ("paper", "model/model_paper.pth", False, "paper_tiles", 0.00695 / 1.5, 1200, 1000, 0.7, 100, 10000, 0, 0.4)
    MOSAIC = ("mosaic", "model/model_mosaic.pth", False, "mosaic_tiles", 0.00035, 800, 600, 0.3, 0.05, 20, 0, 0.4, True)
    EXCAVATION = ("excavation", "model/model_excavation.pth", False, "excavation_tiles", 0.002, 1200, 900, 0.3, 10, 4000, 0, 0.4)
    FLINT = ("flint", "model/model_flint.pth", False, "flint_tiles", 0.00014, 800, 600, 0.5, 0.05, 80, 0, 0.7)

    def __init__(self, name, model, is_walls, tiles_folder, detection_scale, tile_size, stride, max_overlap
                 ,min_size, max_size, margins, score, oklab=False):
        self.label = name
        self.model_name = model
        self.is_walls = is_walls
        self.tiles_folder = tiles_folder
        self.detection_scale = detection_scale
        self.tile_size = tile_size
        self.stride = stride
        self.max_overlap = max_overlap
        self.min_size = min_size
        self.max_size = max_size
        self.margins = margins
        self.detection_score = score
        self.oklab = oklab

        Config.models[self.label] = self

    def model(self) -> Path:
        return Path(config.models_folder, self.model_name)

config = Config()