import argparse
import asyncio
import json
import traceback
from datetime import datetime
from pathlib import Path
from typing import Optional, Tuple

import geopandas
import pandas as pd
import shapely
from PIL import Image
from geopandas import GeoDataFrame
from matplotlib import pyplot as plt
from torch.utils.data import DataLoader
from torchvision.transforms.v2 import Compose
from tqdm import tqdm

from HU import config, tiles_splitter, images_set, plotter
from HU.dataset import HUDataset
import matplotlib.image as mpimg
from HU.model_manager import InferenceParams, ModelManager, TrainParams, InferenceResults, \
    SiteStats
import geopandas as gpd
import torchvision.transforms.v2 as transforms
from HU.config import config, TilesParams, ModelType
from shapely.strtree import STRtree
import numpy as np
from pyproj import CRS, Transformer
from pyproj.aoi import AreaOfInterest
from pyproj.database import query_utm_crs_info

from HU.raster_creator import RasterCreator

non_trained_model = "model/model.pth"
StoneTrackerVersion = 1.1

def create_tiles_params_from_tfw(filename: str, scale: float, crs: str) -> TilesParams:
    """
    Creates the tiles configuration from the TFW file. Note that the CRS should be changed.
    :param filename: TFW file.
    :param scale: target scale - STONE_DETECTION_SCALE or WALLS_DETECTION_SCALE.
    :param crs: the geotiff CRS.
    """
    with open(filename, "r") as f:
        lines = [line.strip() for line in f.readlines()]
    tiles_params = TilesParams()
    tiles_params.source_scale = float(lines[0])
    tiles_params.target_scale = scale if scale > 0 else tiles_params.source_scale
    tiles_params.top_left_utm_x = float(lines[4])
    tiles_params.top_left_utm_y = float(lines[5])
    tiles_params.crs = crs
    tiles_params.margin_top_meters = 2.0
    tiles_params.margin_left_meters = 2.0
    tiles_params.margin_right_meters = 2.0
    tiles_params.margin_bottom_meters = 2.0
    return tiles_params

def cl_create_tiles(args: argparse.Namespace):
    """Tiles splitting via the command line interface."""
    input_folder: Path = args.input
    margin_left = margin_right = margin_top = margin_bottom = args.margins
    zones: Optional[GeoDataFrame] = None
    if args.margin_left is not None:
        margin_left = args.margin_left
    if args.margin_right is not None:
        margin_right = args.margin_right
    if args.margin_top is not None:
        margin_top = args.margin_top
    if args.margin_bottom is not None:
        margin_bottom = args.margin_bottom
    verify_paths([input_folder])

    if input_folder.suffix == ".tfw":
        tfw = input_folder
        output_folder = input_folder.parent
    else:
        output_folder = input_folder
        tfws = list(input_folder.glob("*.tfw"))
        if len(tfws) != 1:
            raise ValueError("Expected single TFW file in input folder")
        tfw = tfws[0]
    if args.zones_file is not None:
        zones = geopandas.read_file(Path(output_folder, args.zones_file))
    tif = tfw.with_suffix(".tif")
    verify_paths([tfw, tif])
    print(f"creating {args.stones_model_type.model} tiles")
    multi_scale = []
    for scale in args.stone_detection_scales:
        tp = create_tiles_params(scale, tfw, args.crs,
                     margin_top_meters=margin_top, margin_left_meters=margin_left,
                     margin_right_meters=margin_right, marging_bottom_meters=margin_bottom)
        tp.tile_width = tp.tile_height = args.stones_model_type.tile_size
        tp.stride_x = tp.stride_y = args.stones_model_type.stride
        multi_scale.append(tp)
    tiles_splitter.create_tiles(
        input_image=tif,
        output_folder=Path(output_folder, args.stones_model_type.tiles_folder), overwrite=args.f, multi_tiles_params=multi_scale, create_thumbnail=True, zones=zones)
    if not args.skip_walls:
        print("creating wall tiles")
        tile_params = [create_tiles_params(ModelType.WALLS.detection_scale, tfw, args.crs,
                     margin_top_meters=margin_top, margin_left_meters=margin_left,
                     margin_right_meters=margin_right, marging_bottom_meters=margin_bottom)]
        tiles_splitter.create_tiles(
            input_image=tif,
            output_folder=Path(output_folder, ModelType.WALLS.tiles_folder), overwrite=args.f, multi_tiles_params=tile_params, create_thumbnail=False)



def create_tiles_params(target_scale:float, tfw_file, crs: str,
                 margin_left_meters=2.0, margin_top_meters=2.0, marging_bottom_meters=2.0, margin_right_meters=2.0) -> TilesParams:
    """Split the orthomosaic. Creates the tiles configuration based on the TFW file. Make sure to check the CRS value.
    scale should be one of the SCALE constants."""
    tiles_params = create_tiles_params_from_tfw(tfw_file, target_scale, crs)
    tiles_params.margin_left_meters = margin_left_meters
    tiles_params.margin_top_meters = margin_top_meters
    tiles_params.margin_bottom_meters = marging_bottom_meters
    tiles_params.margin_right_meters = margin_right_meters
    return tiles_params


def get_transforms(model: ModelType) -> Compose:
    """data augmentation trasnforms for training."""
    _transforms = [
        transforms.RandomHorizontalFlip(p=0.5),
        transforms.RandomVerticalFlip(p=0.5),
        transforms.RandomAffine(degrees=10 if model == ModelType.VERTICAL else 180, translate=(0.1, 0.1), scale=(0.8, 1.2))
    ]

    return transforms.Compose(_transforms)

def detect_shapes(tiles_folder, model_type: ModelType, keep_gt_data: bool, for_training_generation:bool, score_threshold: float, max_overlap: float, batch_size: int,
                  keep_large_stones_before_merge: bool) -> InferenceResults:
    #inference code.
    print(model_type.model())
    model = ModelManager(model_type=model_type, pretrained=True, trained_model_file=model_type.model())
    dataset = HUDataset(image_files=[f for f in Path(tiles_folder).glob(config.tiles_params.tile_prefix + "*.jpg")]
                        , model=model, model_type=model_type,
                        transform=None, load_meta_data=False)
    if len(dataset) == 0:
        print("No images found in the tiles folder: " + str(tiles_folder))
        return InferenceResults()
    loader = DataLoader(dataset, batch_size=batch_size, collate_fn=dataset.loader_collate)
    res = model.inference(input_data=loader, params=InferenceParams(keep_gt_data=keep_gt_data, calc_metrics=False,
                                                                    remove_with_in_shapes=not model_type.is_walls,
                                                                    remove_objects_close_to_bounds=not for_training_generation,
                                                                    score_threshold=score_threshold,
                                                                    max_detections_per_tile=1000, model_type=model_type, max_overlap=max_overlap, remove_large_stones_before_merge=not keep_large_stones_before_merge,
                                                                    oklab=model_type.oklab))
    return res

def cl_generate_annotations(args: argparse.Namespace):
    """Create annotation files via the command line interface."""
    input_folder: Path = args.input
    verify_paths([input_folder])
    config.tiles_params = TilesParams.from_file(Path(input_folder, "tile.json"))[0]
    if args.stones_model_type == ModelType.VERTICAL:
        images_meta = config.tiles_params.images_meta
        for m in images_meta.values():
            m["rotation"] = 0
    config.set_min_max_shape_area_cm2(args.stone_min_sizes[0], args.stone_max_sizes[0])
    res = detect_shapes(input_folder, model_type=args.stones_model_type, keep_gt_data=True, for_training_generation=True,
                        score_threshold=args.stone_score_threshold, max_overlap=args.max_overlap, batch_size=2, keep_large_stones_before_merge=False)
    for tile in res.gt_data:
        target = Path(input_folder, tile.name.replace(".jpg", ".json"))
        if overwrite_or_create_file(target, args):
            with open(target, "w") as f:
                # noinspection PyTypeChecker
                json.dump(tile.to_json(res), f)

def rescale_annotated_tiles(args: argparse.Namespace):
    scale = args.stone_detection_scales[0]
    for image_file in args.input.glob("*.jpg"):
        with Image.open(image_file) as img:
            new_size = (int(img.width * scale), int(img.height * scale))
            resized = img.resize(new_size, Image.Resampling.LANCZOS)
            resized.save(Path(args.output_folder, image_file.name))
    for json_file in args.input.glob("*.json"):
        with open(json_file) as json_data:
            data = json.load(json_data)
        data["imageHeight"] = resized.height
        data["imageWidth"] = resized.width
        for shape in data["shapes"]:
            for p in shape["points"]:
                p[0] *= scale
                p[1] *= scale
        json.dump(data, open(Path(args.output_folder, json_file.name), "w"))

def cl_infer(args: argparse.Namespace) -> Path:
    """Inference of stones and walls via the command line interface.
    Generates the following SHAPE layers:
    {site_name}_walls.shp - walls (usually not used directly)
    {site_name}_stones.shp - stones layer
    {site_name}_walls_stones.shp - intersection between stones and walls - wall stones
    {site_name}_heatmap.tiff - stone density heatmap
    {site_name}_figure.jpg - stone and walls figure for demonstration purposes"""

    input_folder: Path = args.input
    site_name: str = args.site_name
    if site_name == "":
        if input_folder.is_file():
            site_name = input_folder.stem.replace(".", "_")
        else:
            raise Exception("-site_name cannot be empty")
    config.print_device()
    if not input_folder.is_dir():
        input_folder = input_folder.parent
    stone_tiles = Path(input_folder, args.stones_model_type.tiles_folder)
    wall_tiles = Path(input_folder, ModelType.WALLS.tiles_folder)
    output_folder = input_folder
    verify_paths([stone_tiles, Path(stone_tiles, "tile.json"), output_folder])
    walls_file = Path(output_folder, f"{site_name}_walls.gpkg")
    stones_file = Path(output_folder, f"{site_name}.{"shp" if args.shp else "gpkg"}")
    walls_stones_file = Path(output_folder, f"{site_name}_walls_stones.gpkg")
    # heatmap_file = Path(output_folder, f"{site_name}_heatmap.tiff")
    fig_file = Path(output_folder, f"{site_name}_fig.jpg")
    site_stats = SiteStats(site_name)
    if not args.skip_walls:
        verify_paths([wall_tiles, Path(stone_tiles, "tile.json")])
        if overwrite_or_create_file(walls_file, args):
            print("Detecting walls")
            config.tiles_params = TilesParams.from_file(Path(wall_tiles, "tile.json"))[0]
            config.set_min_max_shape_area_cm2(args.wall_min_size, args.wall_max_size)
            res = detect_shapes(wall_tiles, model_type=ModelType.WALLS, keep_gt_data=False,
                              for_training_generation=False, score_threshold=args.wall_score_threshold, max_overlap=args.max_overlap, batch_size=args.batch_size,
                                keep_large_stones_before_merge=args.keep_large_stones_before_merge)
            res.polygons.to_file(str(walls_file))
    if overwrite_or_create_file(stones_file, args):
        polygons = []
        multi_params = TilesParams.from_file(Path(stone_tiles, "tile.json"))
        params: Optional[TilesParams] = None
        for params, stone_min_size, stone_max_size in zip(multi_params, args.stone_min_sizes, args.stone_max_sizes):
            config.tiles_params = params
            config.set_min_max_shape_area_cm2(stone_min_size, stone_max_size)
            model_type = args.stones_model_type
            print("Detecting " + model_type.name + ", score_threshold=" + str(round(args.stone_score_threshold, 2)))
            res = detect_shapes(stone_tiles, model_type=model_type, keep_gt_data=False,
                          for_training_generation=False, score_threshold=args.stone_score_threshold, max_overlap=args.max_overlap, batch_size=args.batch_size,
                                keep_large_stones_before_merge=args.keep_large_stones_before_merge)
            low_mrr = res.polygons["mrr_fill"] <= args.min_mrr
            print("removed stones because of low_mrr:", low_mrr.sum())
            p = res.polygons[~low_mrr]
            low_convex = res.polygons["convex"] <= args.min_convex
            print("removed stones because of low convex:", low_convex.sum())
            p = p.loc[~low_convex]
            polygons.append(p)

        for i in range(len(polygons) - 1):
            for j in range(i + 1, len(polygons)):
                gdf_a = polygons[i]
                gdf_b = polygons[j]
                A = gdf_a.geometry.values
                B = gdf_b.geometry.values
                tree = STRtree(B)
                idx_a, idx_b = tree.query(A, predicate="intersects")
                geom_a = A[idx_a]
                geom_b = B[idx_b]
                intersections = geom_a.intersection(geom_b)
                int_area = np.array([g.area for g in intersections])
                remove = (int_area / geom_a.area) > args.max_overlap
                remove = np.unique(idx_a[remove])
                print(f"removed stones because of overlap with next scale: {remove.shape}")
                polygons[i] = polygons[i].drop(polygons[i].index[remove])
        merged = gpd.GeoDataFrame(pd.concat(polygons, ignore_index=True), crs=polygons[0].crs)
        if args.zones_file is not None:
            zones = geopandas.read_file(Path(output_folder, args.zones_file))
            mask = merged.centroid.intersects(zones.union_all())
            print("removing out of boundaries stones:", (~mask).sum())
            merged = merged[mask]
        if args.shp:
            merged.to_file(str(stones_file))
        else:
            merged.to_file(str(stones_file), driver="GPKG", layer=f"{site_name.split("_", 1)[0]}_{args.stones_model_type.name}")
    stones: GeoDataFrame = gpd.read_file(stones_file)
    if not args.skip_walls and overwrite_or_create_file(walls_stones_file, args):
        walls: GeoDataFrame = gpd.read_file(walls_file)
        ModelManager.find_walls_stones(stones, walls, site_stats).to_file(str(walls_stones_file))
        print("name, mean wall stone area, total wall stone area, detected stones, detected wall stones")
        print(site_stats.to_csv())
    world_width = params.bottom_right_utm_x - params.top_left_utm_x - params.margin_right_meters - params.margin_left_meters
    world_height = params.top_left_utm_y - params.bottom_right_utm_y - params.margin_bottom_meters - params.margin_top_meters
    world_scale = world_height / world_width
    large_size = 60
    if params is not None and not params.thumbnail == "":
        _, ax = plt.subplots(figsize=(large_size if world_scale <= 1 else large_size / world_scale, large_size if world_scale >= 1 else large_size * world_scale))
        img = mpimg.imread(params.thumbnail)
        ax.imshow(img, extent=(params.top_left_utm_x + params.margin_left_meters, params.bottom_right_utm_x - params.margin_right_meters,
                               params.bottom_right_utm_y + params.margin_bottom_meters, params.top_left_utm_y - params.margin_top_meters))
        stones.plot(edgecolor="black", facecolor=(1, 1, 0, 0.2), ax=ax, linewidth=2)
        plt.axis("off")
        plt.title(f"{site_name} - {datetime.now():%Y-%m-%d %H:%M} (Stone Tracker v{StoneTrackerVersion:.2f})")
        plt.tight_layout()
        plt.savefig(fig_file)
    return stones_file

def overwrite_or_create_file(file: Path, args: argparse.Namespace) -> bool:
    if file.exists():
        if args.f:
            if file.is_file():
                file.unlink()
            return True
        print(f"{file} exists. Skipping. Add -f to overwrite")
        return False
    return True

def train_test_split(items, test_size: float, seed: int):
    np.random.seed(seed)
    np.random.shuffle(items)
    cut = int(len(items) * test_size)
    return items[0:cut], items[cut:]

def train_and_evaluate(model_type: ModelType, evaluate: bool, annotation_folder: Path, params: InferenceParams, num_epochs: int):
    """training and evaulation of a model"""
    if not evaluate and not config.device == "cuda":
        raise ValueError("Training requires GPU")
    #either load a non-trained model or the pretrained model (for evaluation).
    if evaluate:
        model = ModelManager(model_type=model_type, pretrained=True, trained_model_file=model_type.model()) #pretrained model.
    else:
        model = ModelManager(model_type=model_type, pretrained=False, trained_model_file=Path(non_trained_model))

    all_images = [f for f in annotation_folder.glob(config.tiles_params.tile_prefix + "*.jpg")]
    train_images, test_images = train_test_split(all_images, test_size=0.2, seed=4)
    # print("skipping images splitting")
    # train_images = all_images
    #print("test_images", test_images)
    train_dataset = HUDataset(image_files=train_images, model=model, model_type=model_type, transform=get_transforms(model_type), load_meta_data=True, preload_to_gpu=True)
    test_dataset = HUDataset(image_files=test_images, model=model, model_type=model_type, load_meta_data=True, transform=None, remove_georeference=True, preload_to_gpu=True)

    train_loader = DataLoader(train_dataset, batch_size=6, shuffle=True, collate_fn=train_dataset.loader_collate)
    test_loader = DataLoader(test_dataset, batch_size=6, shuffle=False, collate_fn=test_dataset.loader_collate)
    train_params = TrainParams(output_file=model_type.model, num_epochs=num_epochs, validate_every_epochs=1)
    if not evaluate:
        model.train(train_loader, test_loader, train_params=train_params)
    #evaluate
    print("evaluate test set. Number of images:", len(test_dataset))
    res = model.inference(input_data=test_loader, params=params)
    config.logger.info(res.metrics.describe(model_type.is_walls))

    res.gt_data = [tile for tile in res.gt_data if 0.9 > tile.metrics.f1_score()]
    res.gt_data.sort(key=lambda tile: tile.name)
    for tile in res.gt_data:
        print(tile.name, tile.metrics.describe(False))
    plotter.plot(res)

    print("evaluate training set. Number of images:", len(train_dataset))
    res = model.inference(input_data=train_loader, params=params)
    config.logger.info(res.metrics.describe(model_type.is_walls))

def verify_paths(paths:list[Path]):
    """verifies that paths exist."""
    for f in paths:
        if not f.exists():
            raise FileNotFoundError(f"{f} does not exist")


def cl_create_raster(args: argparse.Namespace):
    """creates a surface stone area raster, using default settings."""
    input_file: Path = args.input
    verify_paths([input_file])
    output_file = Path(input_file.parent, f"{input_file.stem}raster.tif")
    if not overwrite_or_create_file(output_file, args):
        return
    rc = RasterCreator(geopandas.read_file(input_file))
    rc.create_rasters([10, 30], 5, output_file)

def cl_train_evaluate(args: argparse.Namespace, action: str):
    """Training and/or evaluation of the stone and wall models via the command line interface."""
    config.print_device()
    input_folder: Path = args.input
    evaluate = action == "evaluate"
    stone_tiles_folder = Path(input_folder, args.stones_model_type.tiles_folder)
    wall_tiles_folder = Path(input_folder, ModelType.WALLS.tiles_folder)
    verify_paths([input_folder, stone_tiles_folder, wall_tiles_folder])
    if evaluate:
        print("evaluating", args.stones_model_type)
    else:
        print("training", args.stones_model_type)
    config.tiles_params.target_scale = args.stones_model_type.detection_scale
    config.set_min_max_shape_area_cm2(args.stone_min_sizes[0], args.stone_max_sizes[0])
    params = InferenceParams(model_type=args.stones_model_type, keep_gt_data=True, calc_metrics=True, remove_with_in_shapes=True, max_detections_per_tile=1000)
    params.iou_threshold = args.stone_iou_threshold
    params.score_threshold = args.stone_score_threshold
    train_and_evaluate(args.stones_model_type, evaluate, stone_tiles_folder, params, args.training_epochs)
    # if evaluate:
    #     print("evaluating wall detection")
    # else:
    #     print("training wall model")
    # config.tiles_params.target_scale = WALLS_DETECTION_SCALE
    # config.set_min_max_shape_area_cm2(args.wall_min_size, args.wall_max_size)
    # params = InferenceParams(keep_gt_data=True, calc_metrics=True, remove_with_in_shapes=False, walls=True, max_detections_per_tile=1000)
    # params.score_threshold = args.wall_score_threshold
    # params.covered_threshold = args.wall_covered_threshold
    # train_and_evaluate(True, evaluate, wall_tiles_folder, params, args.training_epochs)

def cl_merge_shapes(args: argparse.Namespace, shape_files: list[Path]):
    shapes = []
    for file in shape_files:
        gdf = gpd.read_file(file)
        gdf["source"] = file.stem
        file.unlink()
        shapes.append(gdf)
    result: GeoDataFrame = pd.concat(shapes, ignore_index=True)
    result.to_file(Path(file.parent, args.merged_file), driver="GPKG")
    print(f"Wrote {len(shapes)} shape files to {args.merged_file}. Total shapes: {len(result)}")




def run_actions_per_file(args: argparse.Namespace, shape_files: list[Path]):
    for action in args.action:
        if action == "create_tiles":
            cl_create_tiles(args)
        elif action == "evaluate" or action == "train":
            cl_train_evaluate(args, action)
        elif action == "infer":
            shape_files.append(cl_infer(args))
        elif action == "generate_annotations":
            cl_generate_annotations(args)
        elif action == "img_to_tif":
            from HU.images_set import ImagesSetManager
            ImagesSetManager.img_to_tif(args)
        elif action == "rescale_annotated":
            rescale_annotated_tiles(args)
        elif action == "create_raster":
            cl_create_raster(args)

def process_args(args: argparse.Namespace):
    args.f = True
    if args.crs_israel:
        args.crs = "EPSG:2039"
    print(args)
    args.skip_walls = True
    args.stones_model_type = config.models[args.model]
    if len(args.stone_detection_scales) == 0:
        args.stone_detection_scales = [args.stones_model_type.detection_scale]
    if args.max_overlap == 0:
        args.max_overlap = args.stones_model_type.max_overlap
    if len(args.stone_min_sizes) == 0:
        args.stone_min_sizes = [args.stones_model_type.min_size]
    if len(args.stone_max_sizes) == 0:
        args.stone_max_sizes = [args.stones_model_type.max_size]
    if args.stone_score_threshold == 0:
        args.stone_score_threshold = args.stones_model_type.detection_score
    if args.margins == -1:
        args.margins = args.stones_model_type.margins
    if args.force_cpu:
        config.device = "cpu"
    inputs = args.input
    shape_files = []
    for input1 in inputs:
        args.input = input1
        run_actions_per_file(args, shape_files)
    if args.action[-1] == "merge":
        cl_merge_shapes(args, shape_files)



async def process_args_from_b4j(args:list):
    parsed_args = parse_args(args)
    try:
        task = asyncio.create_task(asyncio.to_thread(process_args, parsed_args))
        while not task.done():
            await asyncio.sleep(0.5)
            tqdms = list(tqdm._instances)
            for pbar in tqdms:
                print(pbar.n, pbar.total, type(pbar), "size", len(tqdms))
        await task
    except Exception:
        traceback.print_exc()
        raise

def parse_args(args: list = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="StonesTracker", description="Tool to detect stones and walls")
    parser.add_argument("-f", action="store_true", help="Force overwriting of output file")
    parser.add_argument("action", nargs="+",
                        choices=["create_tiles", "evaluate", "train", "infer", "generate_annotations", "merge",
                                 "img_to_tif", "create_tiles_from_images"
                            , "rescale_annotated", "create_raster", "analyze_scores", "planes_to_tifs",
                                 "project_planes"], help="Action to perform")
    parser.add_argument("-input", nargs="+", type=Path, help="Input folder or file")
    parser.add_argument("-crs", default="EPSG:32636",
                        help="Coordinate reference system to use when creating the tiles. Defaults to EPSG:32636")
    parser.add_argument("-crs_israel", action="store_true")
    parser.add_argument("-shp", action="store_true")
    parser.add_argument("-margin_left", default=None, type=float, help="Margin in meters for the tiles creation.")
    parser.add_argument("-margin_top", default=None, type=float, help="Margin in meters for the tiles creation.")
    parser.add_argument("-margin_right", default=None, type=float, help="Margin in meters for the tiles creation.")
    parser.add_argument("-margin_bottom", default=None, type=float, help="Margin in meters for the tiles creation.")
    parser.add_argument("-margins", default=-1, type=float,
                        help="Set all margins in meters for the tiles creation. Can be used together with the margin_xxx keys. Defaults to 2.0")
    parser.add_argument("-stone_min_sizes", nargs="+", default=[], type=float,
                        help="Minimum stone size to infer in cm2. Defaults to 225 (15 * 15)")
    parser.add_argument("-stone_max_sizes", nargs="+", default=[], type=float,
                        help="Maximum stone size to infer in cm2. Defaults to 10000 (100 * 100)")
    parser.add_argument("-stone_detection_scales", nargs="+", default=[], type=float,
                        help="Tiles target scales. Defaults to 0.00695 for stones and 0.003 for vertical")
    parser.add_argument("-wall_min_size", default=225, type=float,
                        help="Minimum wall size to infer in cm2. Defaults to 225")
    parser.add_argument("-wall_max_size", default=1000000, type=float,
                        help="Maximum wall size to infer in cm2. Defaults to 1000000")
    parser.add_argument("-wall_score_threshold", default=0.6, type=float,
                        help="Wall score threshold for detection. Defaults to 0.6")
    parser.add_argument("-stone_score_threshold", type=float, default=0.0, help="Stone score threshold for detection.")
    parser.add_argument("-stone_iou_threshold", default=0.5, type=float,
                        help="Stone IOU threshold for evaluation. Defaults to 0.5")
    parser.add_argument("-wall_covered_threshold", default=0.5, type=float,
                        help="Wall covered threshold for evaluation. Defaults to 0.5")
    parser.add_argument("-training_epochs", default=200, type=int, help="Number of training epochs. Defaults to 200")
    parser.add_argument("-force_cpu", default=False, action="store_true",
                        help="Skip detection of CUDA supported GPU and use CPU")
    parser.add_argument("-site_name", default="", type=str, help="Site name for site inference")
    parser.add_argument("-merged_file", type=Path, help="Merged shape files.")
    parser.add_argument("-model", default="stone", type=str, choices=config.models.keys(),
                        help="Stones model. Defaults to stone")
    parser.add_argument("-min_mrr", default=0.50, type=float, help="Min mrr for stone detections. Defaults to 0.69")
    parser.add_argument("-max_overlap", default=0, type=float,
                        help="Shapes with overlap above threshold will be removed.")
    parser.add_argument("-img_spec", type=float, nargs="+",
                        help="<scale meters>, <scale pixels>, <left coordinate>, <top coordinate>")
    parser.add_argument("-min_convex", default=0.50, type=float, help="Min area to convex hull area ratio.")
    parser.add_argument("-keep_large_stones_before_merge", default=False, type=bool,
                        help="Keep large stones before merging.")
    parser.add_argument("-batch_size", default=8, type=int, help="Inference batch size")
    parser.add_argument("-scale_bar_cm", default=50.0, type=float,
                        help="Size of measured scale bar in cm. Default is 50 cm.")
    parser.add_argument("-site_center", default=[], nargs="+", type=float,
                        help="Site center for scores analysis <x>, <y>.")
    parser.add_argument("-analyze_files", default=[], nargs="+", type=str,
                        help="Input files for scores analysis: <insulas>, <households>, <facades>, <wall points>, <wall stones>, <surface stones>, <tile.json>.")
    parser.add_argument("-zones_file", type=Path, help="File with target polygons. Margins will be ignored if set.")
    return parser.parse_args(args)

if __name__ == '__main__':
    args = parse_args()
    process_args(args)




