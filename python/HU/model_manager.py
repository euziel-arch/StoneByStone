import math
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable, List, Tuple, Union, Any, Optional

import cv2
import numpy as np
import shapely
import torch
import torchvision
from geopandas import GeoDataFrame
from shapely.geometry.polygon import Polygon
from torch import Tensor
from torch.optim import Optimizer
from torchvision import tv_tensors
from torchvision.models.detection.anchor_utils import AnchorGenerator
# noinspection PyProtectedMember
from torchvision.models.detection.faster_rcnn import FastRCNNPredictor
# noinspection PyProtectedMember
from torchvision.models.detection.mask_rcnn import MaskRCNNPredictor, MaskRCNN, MaskRCNN_ResNet50_FPN_Weights
import geopandas as gpd
from torchvision.ops import MultiScaleRoIAlign
from tqdm import tqdm
from shapely import affinity, Point
from HU.config import config, ModelType
import pandas as pd
import copy

@dataclass(slots=True)
class ModelMetrics:
    """Holds the various inferred metrics."""
    number_of_gt_masks: int
    number_of_pred_masks: int
    tp: int
    fp: int
    fn: int
    covered_predictions: int = 0
    covered_groundtruths: int = 0
    precision: float = 0
    recall: float = 0
    iou: float = 0

    def __post_init__(self):
        self.precision = self.tp / (self.fp + self.tp) if (self.fp + self.tp) > 0 else 0
        self.recall = self.tp / (self.fn + self.tp) if (self.fn + self.tp) > 0 else 0
        self.iou = self.tp / (self.tp + self.fp + self.fn) if (self.tp + self.fp + self.fn) > 0 else 0

    @staticmethod
    def combine(metrics: list['ModelMetrics']) -> 'ModelMetrics':
        """combines a list of metrics into a single ModelMetrics object."""
        first = copy.copy(metrics[0])
        for metric in metrics[1:]:
            first.number_of_gt_masks += metric.number_of_gt_masks
            first.number_of_pred_masks += metric.number_of_pred_masks
            first.tp += metric.tp
            first.fp += metric.fp
            first.fn += metric.fn
            first.covered_predictions += metric.covered_predictions
            first.covered_groundtruths += metric.covered_groundtruths
        return ModelMetrics(first.number_of_gt_masks, first.number_of_pred_masks, first.tp, first.fp, first.fn, first.covered_predictions,
                            first.covered_groundtruths)

    @staticmethod
    def empty() -> 'ModelMetrics':
        return ModelMetrics(0, 0, 0, 0, 0)

    def f1_score(self) -> float:
        """Returns the f1 score."""
        return 2 * self.precision * self.recall / (
                    self.precision + self.recall) if self.precision + self.recall > 0 else 1.0
    def covered_gt_percentage(self) -> float:
        """Returns the percentage of ground truth masks covered (see paper)."""
        return self.covered_groundtruths / self.number_of_gt_masks if self.number_of_gt_masks > 0 else 0
    def covered_pred_percentage(self) -> float:
        """Returns the percentage of prediction masks covered (see paper)."""
        return self.covered_predictions / self.number_of_pred_masks if self.number_of_pred_masks > 0 else 0
    def describe(self, walls:bool):
        s = f"precision: {self.precision:.3f}, recall: {self.recall:.3f}, f1: {self.f1_score():.3f}, objects: {self.fp + self.tp}"
        if walls:
            s += f", covered_gt: {self.covered_gt_percentage():.3f}" \
            f", covered_pred: {self.covered_pred_percentage():.3f}"
        return s

@dataclass(slots=True)
class TileData:
    name: str
    masks: tv_tensors.Mask = None
    boxes: tv_tensors.BoundingBoxes = None
    labels: Tensor = None
    img: Tensor = None
    top_left_x: float = 0
    top_left_y: float = 0
    bottom_right_x: float = 0
    bottom_right_y: float = 0
    ix: float = 0
    iy: float = 0
    metrics: Optional[ModelMetrics] = None

    def as_polygon(self) -> Polygon:
        """Converts the tile data bounds to a shapely Polygon."""
        return shapely.geometry.box(self.top_left_x, self.bottom_right_y, self.bottom_right_x, self.top_left_y)

    def center(self) -> Point:
        return Point((self.top_left_x + self.bottom_right_x) / 2, (self.top_left_y + self.bottom_right_y) / 2)

    def convert_world_polygon_to_screen_polygon(self, polygon: Polygon) -> Polygon:
        """Converts a tile polygon from world to screen."""
        p = affinity.translate(polygon, -self.top_left_x, -self.top_left_y)
        p = affinity.scale(p, 1 / config.tiles_params.target_scale, -1 / config.tiles_params.target_scale, origin=(0, 0))
        return p

    def convert_screen_polygon_to_world(self, polygon: Polygon) -> Polygon:
        """Converts a tile polygon from screen to world."""
        p = affinity.scale(polygon, config.tiles_params.target_scale, -config.tiles_params.target_scale, origin=(0, 0))
        return affinity.translate(p, self.top_left_x, self.top_left_y)

    def to_json(self, inference_results) -> dict:
        """Converts the tile data into Labelme JSON. Used for the annotation generation."""
        data = {"version": "5.5.0", "imageData": None, "imageHeight": 800, "imageWidth": 800, "imagePath": self.name, "flags": {}}
        shapes = []
        data["shapes"] = shapes
        relevant_mask = inference_results.polygons.within(self.as_polygon())
        polygons = inference_results.polygons[relevant_mask]
        polygons = [self.convert_world_polygon_to_screen_polygon(p) for p in polygons.geometry]
        for polygon in polygons:
            p = {"label": "stone", "group_id": None, "description": "", "flags": {}, "mask": None, "shape_type": "polygon"}
            shapes.append(p)
            points = []
            p["points"] = points
            for pp in polygon.exterior.coords:
                points.append(list(pp))
        return data

@dataclass(slots=True)
class SiteStats:
    name: str
    mean_wall_stone_area: float = 0.0
    total_wall_stone_area: float = 0.0
    detected_stones: int = 0
    detected_walls_stones: int = 0

    def to_csv(self) -> str:
        """Returns name, mean wall stone are (cm^2), total wall stone area (m^2), #detected stones, #detected wall stones"""
        return f"{self.name},{self.mean_wall_stone_area * 10000:.0f},{self.total_wall_stone_area:.0f},{self.detected_stones},{self.detected_walls_stones}"

@dataclass(slots=True)
class InferenceParams:
    """Inference configuration. Make sure to set the walls boolean parameter correctly - True for walls detection."""
    model_type: ModelType
    score_threshold: float = 0.3
    mask_score_threshold: float = 0.4
    iou_threshold: float = 0.5
    calc_metrics: bool = False
    keep_gt_data: bool = False
    remove_objects_close_to_bounds: bool = False
    remove_with_in_shapes: bool = False
    walls_merging_buffer: float = 2.0
    covered_threshold: float = 0.70
    max_detections_per_tile: int = 200
    max_overlap: float = 0.7
    remove_large_stones_before_merge: bool = True
    oklab: bool = False
    def shape_name(self) -> str:
        return "stone" if not self.model_type.is_walls else "wall"

@dataclass(slots=True)
class InferenceResults:
    polygons: GeoDataFrame = None
    gt_data: list[TileData] = field(default_factory=list)
    metrics: Optional[ModelMetrics] = None



@dataclass(slots=True)
class TrainParams:
    output_file:Union[Path,str]
    num_epochs: int = 20
    validate_every_epochs:int = 1

num_classes = 2 #background + stone
class ModelManager:
    def __init__(self,  model_type: ModelType, pretrained:bool, trained_model_file: Path = ""):
        """
        Prepares the model
        :param pretrained: True if the fine-tuned weights should be loaded.
        :param trained_model_file: The fine-tuned weights.
        """
        weight = MaskRCNN_ResNet50_FPN_Weights.DEFAULT
        # if model_type == ModelType.MOSAIC:
        #     anchor_sizes = ((16,), (32,), (64,), (128,), (256,))
        #     aspect_ratios = (0.75, 1.0, 1.33)
        #
        # else:
        anchor_sizes = ((32,), (64,), (128,), (256,), (512,))
        aspect_ratios = (0.5, 1.0, 2.0)
        anchor_generator = AnchorGenerator(
            sizes=anchor_sizes,
            aspect_ratios=(aspect_ratios,) * len(anchor_sizes)
        )
        model:MaskRCNN = torchvision.models.detection.maskrcnn_resnet50_fpn(weights=weight, rpn_anchor_generator=anchor_generator)
        in_features = model.roi_heads.box_predictor.cls_score.in_features
        model.roi_heads.box_predictor = FastRCNNPredictor(in_features, num_classes)
        in_features_mask = model.roi_heads.mask_predictor.conv5_mask.in_channels
        hidden_layer = 256
        model.roi_heads.mask_predictor = MaskRCNNPredictor(
            in_features_mask,
            hidden_layer,
            num_classes
        )

        if pretrained:
            model.load_state_dict(torch.load(trained_model_file, weights_only=True, map_location=config.device))
        model = model.to(config.device)
        self.model = model
        self.preprocess_img = weight.transforms()
        # print("Anchor sizes:", model.rpn.anchor_generator.sizes)
        # print("Aspect ratios:", model.rpn.anchor_generator.aspect_ratios)
        # print("Anchors per location:", model.rpn.anchor_generator.num_anchors_per_location())

    def inference(self, input_data:Iterable[Iterable[TileData]], params: InferenceParams) -> InferenceResults:
        """
        Inferrs the input images.
        :param input_data: a DataLoader that wraps a HUDataset.
        :param params: Inference parameters.
        :return: Inference results.
        """
        model = self.model
        model.eval()
        res = InferenceResults()
        frames:list[GeoDataFrame] = []
        metrics:list[ModelMetrics] = []
        model.roi_heads.detections_per_img = params.max_detections_per_tile


        warn_max_detections_once = True
        pbar = tqdm(input_data, desc="infering images")
        total = 0
        for batch in pbar:
            with torch.inference_mode():
                outputs = self.model([td.img for td in batch])
            for tile, output in zip(batch, outputs):
                masks:Tensor = output["masks"].squeeze(axis=1)
                if masks.shape[0] == model.roi_heads.detections_per_img and warn_max_detections_once:
                    print(f"The configured max detections per tile reached")
                    warn_max_detections_once = False
                scores:Tensor = output["scores"]
                # labels:Tensor = output["labels"]
                score_mask:Tensor = scores > params.score_threshold
                masks = (masks[score_mask, :, :] > params.mask_score_threshold).to(dtype=torch.uint8)
                if params.remove_with_in_shapes:
                    masks = self.remove_large_small_masks_and_within_masks(masks, params.max_overlap, params.remove_large_stones_before_merge)
                polygons, kept_ix, clrs = self._convert_masks_to_polygons(masks, tile, remove_objects_close_to_bounds=params.remove_objects_close_to_bounds,
                                                                    epsilon_ratio=0.001 if params.model_type.is_walls else 0.01, oklab=params.oklab)


                tile_name = tile.name.replace(".jpg", "")
                total += len(polygons)
                if params.oklab:
                    clrs = np.array(clrs).reshape(-1, 3)
                    clrs_dict = {"clr_l": clrs[:, 0], "clr_a": clrs[:, 1], "clr_b": clrs[:, 2]}
                else:
                    clrs_dict = {"colors": clrs}
                frames.append(self.rotate_frame(gpd.GeoDataFrame(data={"geometry": polygons, "tile": tile_name} | clrs_dict, crs=config.tiles_params.crs), tile))
                if params.keep_gt_data:
                    res.gt_data.append(tile)
                if params.calc_metrics:
                    if tile.masks is None:
                        print("skipping metrics calculation")
                    else:
                        if params.model_type.is_walls:
                            tile.metrics = self._calc_walls_metrics(masks, tile.masks, params.covered_threshold)
                        else:
                            tile.metrics  = self._calc_metrics(masks, tile.masks, params.iou_threshold)
                        metrics.append(tile.metrics)

            pbar.set_postfix(detected=f"{total}")
        res.polygons = pd.concat(frames)
        res.polygons.reset_index(inplace=True, drop=True)
        if params.max_overlap > 0:
            s = len(res.polygons)
            res.polygons = self.remove_overlapping_shapes(res.polygons, params.max_overlap)
            print("removed because global overlapping:", (s - len(res.polygons)))
        res.polygons[config.shape_id_column] = res.polygons.index
        # noinspection PyTypeChecker
        if not params.model_type.is_walls:
            res.polygons = self._add_meta_to_polygons(res.polygons)
        config.logger.info(f"{len(res.polygons)} {params.shape_name()}s were detected")
        if params.calc_metrics:
            res.metrics = ModelMetrics.combine(metrics)

        return res

    def remove_overlapping_shapes(self, gdf: GeoDataFrame, threshold: float) -> GeoDataFrame:
        left, right = gdf.sindex.query(
            gdf.geometry,
            predicate="intersects"
        )
        mask = left < right
        left = left[mask]
        right = right[mask]

        remove = set()

        for i, j in zip(left, right):
            if i in remove or j in remove:
                continue

            a = gdf.geometry.iloc[i]
            b = gdf.geometry.iloc[j]

            intersection_area = a.intersection(b).area

            smaller_area = min(a.area, b.area)

            if intersection_area / smaller_area >= threshold:
                if a.area < b.area:
                    remove.add(i)
                else:
                    remove.add(j)

        return gdf.iloc[
            [i for i in range(len(gdf)) if i not in remove]
        ].copy()

    def rotate_frame(self, frame:GeoDataFrame, tile: TileData) -> GeoDataFrame:
        if config.tiles_params.image_set:
            rotation = config.tiles_params.images_meta[tile.name]["rotation"]
            center = tile.center()
            frame["geometry"] = frame.geometry.apply(
                lambda g: shapely.affinity.rotate(g, -rotation, origin=center)
            )
            frame["image"] = config.tiles_params.images_meta[tile.name]["name"]
        return frame

    def remove_large_small_masks_and_within_masks (self, masks:Tensor, max_overlap: float, remove_large_before_merge: bool) -> Tensor:
        """Removes masks that are overlapped by other masks"""
        masks_sizes = masks.sum(dim=(1, 2))
        big_enough = masks_sizes >= int(config.min_area_screen)
        if remove_large_before_merge:
            not_too_big = masks_sizes <= int(config.max_area_screen)
            big_enough = big_enough & not_too_big
        masks = masks[big_enough]
        masks_sizes = masks_sizes[big_enough]
        if masks.shape[0] == 0:
            return masks
        N = masks.shape[0]
        masks_flat = masks.view(N, -1).float()
        intersections = torch.mm(masks_flat, masks_flat.T)
        intersections.fill_diagonal_(0)
        max_intersection_values, max_indices = torch.max(intersections, dim=1)
        overlaped_masks_ix = max_intersection_values >= masks_sizes * max_overlap

        for overlap_ix in torch.nonzero(overlaped_masks_ix).ravel():
            intersected_with_size = masks_sizes[max_indices[overlap_ix]]
            my_size = masks_sizes[overlap_ix]
            if intersected_with_size == 0 or intersected_with_size >= my_size:
                masks_sizes[overlap_ix] = 0

        masks = masks[(masks_sizes > 0) & (masks_sizes <= int(config.max_area_screen))]
        return masks

    def _calc_walls_metrics(self, pred_masks: Tensor, gt_masks: Tensor, threshold: float) -> ModelMetrics:
        """Calculates the detected walls metrics"""
        bool_pred_masks = pred_masks > 0
        bool_gt_masks = gt_masks > 0
        if gt_masks.shape[0] == 0:
            return ModelMetrics.empty()
        bool_pred_masks_flatten = bool_pred_masks.any(dim=0)
        bool_gt_masks_flatten = bool_gt_masks.any(dim=0)
        tp = bool_pred_masks_flatten & bool_gt_masks_flatten
        fp = bool_pred_masks_flatten & ~bool_gt_masks_flatten
        fn = bool_gt_masks_flatten & ~bool_pred_masks_flatten
        intersection = bool_pred_masks & bool_gt_masks_flatten
        covered_preds = (intersection.sum(dim=(1, 2)) / bool_pred_masks.sum(dim=(1, 2)) > threshold).sum()

        intersection = bool_gt_masks & bool_pred_masks_flatten
        covered_gt = (intersection.sum(dim=(1, 2)) / bool_gt_masks.sum(dim=(1, 2)) > threshold).sum()
        res = ModelMetrics(number_of_gt_masks=bool_gt_masks.shape[0], number_of_pred_masks=bool_pred_masks.shape[0],
                           tp=tp.sum().item(), fp=fp.sum().item(), fn=fn.sum().item(),
                            covered_groundtruths=covered_gt.item(), covered_predictions=covered_preds.item())
        return res




    def _calc_metrics(self, pred_masks:Tensor, gt_masks:Tensor, iou_threshold:float) -> ModelMetrics:
        bool_pred_masks = pred_masks > 0
        bool_gt_masks = gt_masks > 0
        if gt_masks.shape[0] == 0:
           return ModelMetrics.empty()
        pred_masks_sizes = bool_pred_masks.sum(dim=(1, 2))
        gt_masks_sizes = bool_gt_masks.sum(dim=(1, 2))
        if gt_masks_sizes.sum() == 0:
            return ModelMetrics.empty()
        tp = 0
        fp = 0
        detected_masks = torch.zeros(len(gt_masks), device=pred_masks.device, dtype=bool)
        for ix, (pred_mask_size, pred_mask) in enumerate(zip(pred_masks_sizes, bool_pred_masks)):
            intersections = pred_mask & bool_gt_masks
            intersection, gt_index = torch.max(intersections.sum(dim=(1, 2)), dim=0)
            iou = intersection / (gt_masks_sizes[gt_index] + pred_mask_size - intersection)
            if iou >= iou_threshold:
                if not detected_masks[gt_index]:
                    tp += 1
                    detected_masks[gt_index] = True
            else:
                fp += 1
        gt_masks_sizes = bool_gt_masks.sum(dim=(1, 2)) * ~detected_masks
        fn = ((gt_masks_sizes > config.min_area_screen) & (gt_masks_sizes < config.max_area_screen)).nonzero().shape[0]
        return ModelMetrics(number_of_gt_masks=bool_gt_masks.shape[0], number_of_pred_masks=bool_pred_masks.shape[0],
                           tp=tp, fp=fp, fn=fn)

    def merge_walls(self, polygons:GeoDataFrame, buffer_size:float) -> GeoDataFrame:
        """Not used. Merges wall polygons"""
        polygons.geometry = polygons.geometry.buffer(0)
        buffered:GeoDataFrame = polygons.copy()
        buffered.geometry = buffered.geometry.buffer(buffer_size)
        intersections = polygons.sjoin(buffered, predicate="within", how="inner")
        ix_to_keep = []
        for ix, wall in polygons.itertuples():
            if ix in intersections.index and len(intersections.loc[ix].shape) > 1:
                match = intersections[(intersections.index == ix) & (intersections["index_right"] != ix)]
                other = polygons.loc[match.iloc[0, 1]]
                other_polygon = other.geometry
                other_ix = other.name
                other_polygon = other_polygon.buffer(0).union(polygons.loc[ix].geometry.buffer(0))
                polygons.at[other_ix, "geometry"] = other_polygon
                intersections = intersections[intersections["index_right"] != ix]

            else:
                ix_to_keep.append(ix)
        return polygons[polygons.index.isin(ix_to_keep)]

    @classmethod
    def find_walls_stones(cls, stones: GeoDataFrame, walls: GeoDataFrame, site_stats: SiteStats) -> GeoDataFrame:
        stone_centroids = stones.copy()
        stone_centroids.geometry = stone_centroids.geometry.centroid
        walls["wall_area"] = walls.geometry.area
        stones_inside_walls = stone_centroids.sjoin(walls, how="inner", predicate="within")
        stones_inside_walls.rename(columns={
            "shape_id_left": "stone_id",
            "shape_id_right": "wall_id"
        }, inplace=True)
        stones_inside_walls.drop(columns=["index_right"], inplace=True)
        unique_stones = stones_inside_walls[~stones_inside_walls.index.duplicated(keep="first")]
        site_stats.detected_stones = len(stones)
        site_stats.detected_walls_stones = len(unique_stones)
        site_stats.total_wall_stone_area = unique_stones["area"].sum()
        site_stats.mean_wall_stone_area = site_stats.total_wall_stone_area / site_stats.detected_walls_stones
        stones_inside_walls.geometry = stones.geometry.buffer(0)
        stones_inside_walls = stones_inside_walls.dissolve(by="wall_id",
                                                           aggfunc={
                                                               "area": ["sum", "mean"],
                                                               "mrr_fill": ["mean"],
                                                               "wall_area": "first"}
                                                           )
        stones_inside_walls.columns = [str(s) for s in stones_inside_walls.columns]
        stones_inside_walls.rename(columns={
            "('area', 'sum')": "st_ar_sum",
            "('area', 'mean')": "st_ar_mean",
            "('mrr_fill', 'mean')": "mrr_mean",
            "('wall_area', 'first')": "wall_area",
        }, inplace=True)
        config.logger.info(f"{len(stones_inside_walls)} walls stones.")
        return stones_inside_walls

    def _box_length(self, box: Polygon) -> float:
        coords = list(box.exterior.coords)
        l1 = math.sqrt((coords[0][0] - coords[1][0]) ** 2 + (coords[0][1] - coords[1][1]) ** 2)
        l2 = math.sqrt((coords[1][0] - coords[2][0]) ** 2 + (coords[2][1] - coords[1][1]) ** 2)
        return max(l1, l2)


    def _add_meta_to_polygons(self, data: GeoDataFrame) -> GeoDataFrame:
        mrr = data.minimum_rotated_rectangle()
        convex = data.convex_hull
        data["mrr_fill"] = data.geometry.area / mrr.geometry.area
        coords = shapely.get_coordinates(mrr).reshape(-1, 5, 2)
        edges = coords[:, 1:3] - coords[:, 0:2]
        lengths = np.linalg.norm(edges, axis=2)
        data["box_len"] = lengths.max(axis=1)
        data["area"] = data.geometry.area
        data["convex"] = data.geometry.area / convex.area
        return data

    def rgb_to_oklab(self, rgb: torch.Tensor) -> torch.Tensor:
        rgb = torch.where(
            rgb <= 0.04045,
            rgb / 12.92,
            ((rgb + 0.055) / 1.055) ** 2.4,
        )

        M1 = torch.tensor([
            [0.4122214708, 0.5363325363, 0.0514459929],
            [0.2119034982, 0.6806995451, 0.1073969566],
            [0.0883024619, 0.2817188376, 0.6299787005],
        ], device=rgb.device, dtype=rgb.dtype)

        lms = rgb @ M1.T
        lms = torch.clamp(lms, min=1e-10).pow(1 / 3)

        M2 = torch.tensor([
            [0.2104542553, 0.7936177850, -0.0040720468],
            [1.9779984951, -2.4285922050, 0.4505937099],
            [0.0259040371, 0.7827717662, -0.8086757660],
        ], device=rgb.device, dtype=rgb.dtype)

        return lms @ M2.T

    def _convert_masks_to_polygons(self, mask_tensor:Tensor,
                                   tile:TileData, remove_objects_close_to_bounds:bool, epsilon_ratio=0.01, oklab:bool=True) -> Tuple[List[Polygon], List[int], List[int]]:
        polygons = []
        clrs = []
        mean_clr = 0
        if oklab:
            clr_flat = self.rgb_to_oklab(tile.img.permute(1, 2, 0)).reshape(-1, 3)
        else:
            weights = torch.tensor([0.299, 0.587, 0.114], device=mask_tensor.device).view(3, 1, 1)
            gray = (tile.img * weights).sum(0)
            clr_flat = gray.view(-1)
        if mask_tensor.shape[0] > 0:
            masks_flat = mask_tensor.view(mask_tensor.shape[0], -1).float()
            counts = masks_flat.sum(1)
            if oklab:
                mean_clr = (masks_flat @ clr_flat) / counts[:, None]
            else:
                mean_clr = (masks_flat @ clr_flat) / counts
        ix_to_keep = []
        masks = mask_tensor.detach().cpu().numpy()
        for ix, mask in enumerate(masks):
            contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
            if len(contours) == 0:
                continue
            largest_contour = max(contours, key=cv2.contourArea)
            epsilon = epsilon_ratio * cv2.arcLength(largest_contour, True)
            simplified_contour = cv2.approxPolyDP(largest_contour, epsilon, True)
            vertices = [(point[0][0], point[0][1]) for point in simplified_contour]
            if len(vertices) < 4:
                continue
            poly = Polygon(vertices)
            if remove_objects_close_to_bounds:
                if not poly.centroid.within(config.tiles_params.bounds_to_discard_detected_objects_screen_cord(tile.ix, tile.iy)):
                    continue
            poly = tile.convert_screen_polygon_to_world(poly)
            if poly.area < config.min_area_meter:
                continue
            try:
                polygons.append(poly)
                ix_to_keep.append(ix)
                if oklab:
                    clrs.append(mean_clr[ix].cpu())
                else:
                    clrs.append(int(mean_clr[ix] * 255))
            except Exception as e:
                print("error: " + str(e) + "\n" + str(vertices))
        return polygons, ix_to_keep, clrs


    def train(self, train_loader:Iterable[Iterable[TileData]], test_loader:Iterable[Iterable[TileData]], train_params:TrainParams) \
            -> list[dict]:
        self.model.train()
        params = [p for p in self.model.parameters() if p.requires_grad]
        optimizer = torch.optim.SGD(
            params,
            lr=0.005,
            momentum=0.9,
            weight_decay=0.0005
        )
        model = self.model
        model.roi_heads.detections_per_img = 1000
        model.roi_heads.fg_bg_sampler.batch_size_per_image = 2048
        model.roi_heads.fg_bg_sampler.positive_fraction = 0.5
        scaler = torch.amp.GradScaler()
        n = time.time()
        loss_tracker: list[dict] = []
        min_loss: float = math.inf
        for epoch in range(train_params.num_epochs):
            log = []
            loss = self._train_single_epoch(train_loader, optimizer, scaler)
            log.append(f", training loss: {loss :.2f}")
            if train_params.validate_every_epochs > 0 and (epoch % train_params.validate_every_epochs == 0 or epoch == train_params.num_epochs - 1):
               loss = self._calc_validation_loss(test_loader, loss_tracker)
               log.append(f", validation loss: {loss :.2f}")
               if loss < min_loss:
                    min_loss = loss
                    log.append("     *** new min loss!")
            log.insert(0, f"Epoch {epoch} - time: {time.time() - n:.2f} seconds")
            print("".join(log))
        print(f"saving weights: {train_params.output_file}")
        print(f"val loss: {min_loss:.2f}")
        torch.save(self.model.state_dict(), train_params.output_file)
        return loss_tracker

    # noinspection PyTypeChecker
    def _train_single_epoch(self, train_loader:Iterable[Iterable[TileData]], optimizer:Optimizer, scaler) -> float:
        accumulated_loss = 0.0
        accumulated_counter = 0
        for batch in train_loader:
            optimizer.zero_grad()
            images, targets = self._batch_to_image_and_targets(batch)
            with torch.amp.autocast("cuda", enabled=scaler is not None):
                loss_dict: dict[Any, Tensor] = self.model(images, targets)
                total_loss: Tensor = sum(l for l in loss_dict.values())
            if not math.isfinite(total_loss):
                print(f"Loss is {total_loss}, stopping training")
                sys.exit(1)

            scaler.scale(total_loss).backward()
            scaler.step(optimizer)
            scaler.update()
            accumulated_loss += total_loss.item()
            accumulated_counter += 1
        return  accumulated_loss / accumulated_counter

    # noinspection PyTypeChecker
    def _calc_validation_loss(self, val_loader:Iterable[Iterable[TileData]], loss_tracker:list[dict]) -> float:
        accumulated_loss = 0.0
        accumulated_counter = 0
        loss_tracker_per_batch = []
        for batch in val_loader:
            images, targets = self._batch_to_image_and_targets(batch)
            with torch.no_grad():
                loss_dict: dict[Any, Tensor] = self.model(images, targets)
                loss_tracker_per_batch.append(loss_dict)
                total_loss: Tensor = sum(l for l in loss_dict.values())
                accumulated_loss += total_loss.item()
                accumulated_counter += 1
        epoch_loss = {}
        for key in loss_tracker_per_batch[0].keys():
            loss = 0
            for dic in loss_tracker_per_batch:
                loss += dic[key]
            epoch_loss[key] = loss / accumulated_counter
        loss_tracker.append(epoch_loss)
        # params = InferenceParams(keep_gt_data=True, calc_metrics=True, remove_with_in_shapes=True, walls=True)
        # params.score_threshold = 0.6
        # # config.set_min_max_stone_area_cm2(0 * 15 * 15, 100 * 100)
        # res = self.inference(input_data=val_loader, params=params)
        # self.model.train()
        # res.print_scores()
        return accumulated_loss / accumulated_counter



    def _batch_to_image_and_targets(self, batch:Iterable[TileData]) -> Tuple[List[Tensor], list[dict[str, Tensor]]]:
        images = [td.img for td in batch]
        targets = [{"boxes": td.boxes, "masks": td.masks, "labels": td.labels} for td in batch]
        return images, targets