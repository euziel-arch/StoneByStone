import json
import re
from pathlib import Path
from typing import Tuple, Optional

import torch
from PIL import Image
import torchvision.io
from PIL.ImageDraw import ImageDraw
from torch import Tensor
from torch.utils.data import Dataset
from torchvision import tv_tensors
from torchvision.transforms.v2 import Compose

from HU.model_manager import TileData, ModelManager
from HU.config import config, ModelType, TilesParams
import torchvision.transforms.v2 as transforms


class HUDataset(Dataset):
    def __init__(self, image_files:list[Path], model:ModelManager, model_type: ModelType, load_meta_data=True, transform:Compose=None, remove_georeference:bool = False, preload_to_gpu:bool = False):
        """
        Creates a dataset of tiles.
        :param image_files: list of tiles.
        :param model: the ModelManager
        :param model_type: type of model that will be used with dataset.
        :param load_meta_data: whether to load the annotations file if available. True by default.
        :param transform: optional augmentation transform methods.
        :param remove_georeference: whether to set fake coordinates to the inferred tiles. False by default.
        """
        super().__init__()
        self.load_meta_data = load_meta_data
        self.model = model
        self.transform = transform
        self.remove_georeference = remove_georeference
        self.model_type = model_type
        self.images_files = image_files
        if preload_to_gpu:
            self.images = self.prepare_images(image_files)
        else:
            self.images = []

    def prepare_images(self, image_files:list[Path]) -> dict[Path, torch.Tensor]:
        images = {}
        for image_file in image_files:
            images[image_file] = torchvision.io.image.decode_image(str(image_file)).to(config.device)
        return images

    def __getitem__(self, index) -> TileData:
        """Called by the model. Gets a TileData based on the index."""
        file = self.images_files[index]
        if self.images:
            img = self.images[file]
        else:
            img = torchvision.io.image.decode_image(str(file)).to(config.device)
        td = TileData(img=img, name=str(file.name))
        json_file = Path(file.parent, file.stem + ".json")
        if self.load_meta_data and json_file.exists():
            with open(json_file, "r") as f2:
                data = json.load(f2)
            masks = []
            labels = []
            for d in data["shapes"]:
                points = [(p[0], p[1]) for p in d["points"]]
                masks.append(tv_tensors.Mask(self.create_polygon_mask((td.img.shape[2], td.img.shape[1]), points)))
                labels.append(1)
            if masks:
                td.masks = tv_tensors.Mask(torch.concat([mask for mask in masks], dim=0)).to(config.device)
                td.boxes = tv_tensors.BoundingBoxes(torchvision.ops.masks_to_boxes(td.masks), format="XYXY",
                                                 canvas_size=(td.img.shape[1], td.img.shape[2])).to(config.device)
                td.labels = torch.tensor(labels).to(config.device)
            else:
                td.masks = tv_tensors.Mask(torch.empty(0, td.img.shape[2], td.img.shape[1])).to(config.device)
                td.boxes = tv_tensors.BoundingBoxes(torch.empty(0, 4), format="XYXY",
                                                 canvas_size=(td.img.shape[1], td.img.shape[2])).to(config.device)
                td.labels = torch.tensor([], dtype=torch.int64).to(config.device)
        match = re.match(pattern=config.tiles_params.tile_prefix + r"\d?_([\d\.]+)_([\d\.]+)$", string=file.stem)
        fake_factor = 10 if self.remove_georeference else 1
        td.ix = float(match[1])
        td.iy = float(match[2])
        td.top_left_x, td.top_left_y, td.bottom_right_x, td.bottom_right_y = self.calc_coordinates(config.tiles_params, td.ix * fake_factor, td.iy * fake_factor)

        if self.transform is not None:
            td.img, td.boxes, td.masks, td.labels = self.transform((td.img, td.boxes, td.masks, td.labels))
        td.masks, td.boxes, td.labels, _ = self.sanitize_masks(config.min_area_screen, config.max_area_screen,
            td.masks, td.boxes, td.labels)
        td.img = self.model.preprocess_img(td.img)
        return td

    def __len__(self) -> int:
        return len(self.images_files)

    @staticmethod
    def calc_coordinates(tp: TilesParams, ix, iy):
        """Calculates the coordinates of the tile at the given index."""
        x = tp.top_left_utm_x + tp.margin_left_meters + (tp.stride_x * ix) * tp.target_scale
        y = tp.top_left_utm_y - tp.margin_top_meters - (tp.stride_y * iy) * tp.target_scale
        x2 = x + tp.tile_width * tp.target_scale
        y2 = y - tp.tile_height * tp.target_scale
        return x, y, x2, y2

    @staticmethod
    def loader_collate(batch):
        return batch

    @staticmethod
    def create_polygon_mask(image_size, vertices):
        """converts the list of annotated points to an image with masks that is used during training."""
        mask_img = Image.new('L', image_size, 0)
        ImageDraw(mask_img, 'L').polygon(vertices, fill=1)
        return mask_img

    @staticmethod
    def sanitize_masks(min_area: float, max_area: float,
                       masks:Optional[Tensor], boxes:Optional[Tensor], labels:Optional[Tensor]) -> Tuple[Optional[Tensor], Optional[Tensor], Optional[Tensor], Optional[Tensor]]:
        """Removes the masks, boxes and labels that are outside the area thresholds."""
        if masks is None or masks.shape[0] == 0:
            return masks, boxes, labels, None
        sums = masks.sum(dim=(1, 2))
        ix_to_keep = (sums >= int(min_area)) & (sums <= int(max_area))
        masks = masks[ix_to_keep, :, :]
        if boxes is not None:
            boxes = boxes[ix_to_keep, :]
        if labels is not None:
            labels = labels[ix_to_keep]
        return masks, boxes, labels, ix_to_keep