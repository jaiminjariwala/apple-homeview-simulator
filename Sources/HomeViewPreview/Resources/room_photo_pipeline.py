"""Prepare interactive lighting from one room photo on Apple silicon."""
import argparse
import fcntl
import json
from pathlib import Path
import subprocess
import sys
import tempfile

import cv2
import numpy as np
from PIL import Image

FIXTURE_TYPES = [
    "a pendant light", "a chandelier", "a wall sconce", "a table lamp",
    "a floor lamp", "a recessed ceiling light", "a flush mount ceiling light",
]


def string_emitters(image, box):
    """Find small, repeated highlights within a detected string of bulbs."""
    x1, y1, x2, y2 = box
    w, h = image.size
    rgb = np.asarray(image)
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    diameter = max(9, round(min(w, h) * 0.023)) | 1
    opening = cv2.morphologyEx(gray, cv2.MORPH_OPEN,
                              cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (diameter, diameter)))
    bright = (rgb[..., 0] >= 237) & (rgb[..., 1] >= 220)
    highlights = (bright & (cv2.subtract(gray, opening) >= 25)).astype(np.uint8)
    left, top = max(0, int((x1 - 0.025) * w)), max(0, int((y1 - 0.025) * h))
    right, bottom = min(w, int((x2 + 0.025) * w)), min(h, int((y2 + 0.035) * h))
    # A strand running along a shelf may continue down at the photo edge.
    extension = min(h, bottom + round(0.065 * h)) if x1 < 0.045 or x2 > 0.955 else bottom
    region = highlights[top:extension, left:right].copy()
    if extension > bottom:
        if x1 < 0.045:
            region[bottom-top:, round(0.075 * w):] = 0
        else:
            region[bottom-top:, :max(0, round(0.925 * w) - left)] = 0
    count, _, stats, centers = cv2.connectedComponentsWithStats(region)
    points = []
    for index in range(1, count):
        _, _, width, height, area = stats[index]
        if 3 <= area <= w * h * 0.00032 and max(width, height) <= 3.5 * min(width, height):
            x, y = centers[index]
            points.append([(x + left) / w, (y + top) / h, max(2, (area / np.pi)**0.5) / min(w, h)])
    return points


def detect_room(image):
    import torch
    from transformers import AutoModelForZeroShotObjectDetection, AutoProcessor

    name = "IDEA-Research/grounding-dino-tiny"
    processor = AutoProcessor.from_pretrained(name)
    model = AutoModelForZeroShotObjectDetection.from_pretrained(name, use_safetensors=True)
    def predictions(photo, labels, threshold, text_threshold=0.22):
        inputs = processor(images=photo, text=[labels], return_tensors="pt")
        with torch.inference_mode():
            output = model(**inputs)
        result = processor.post_process_grounded_object_detection(
            output, inputs.input_ids, threshold=threshold, text_threshold=text_threshold,
            target_sizes=[(photo.height, photo.width)],
        )[0]
        dimensions = [photo.width, photo.height] * 2
        return [
            (score, np.clip(np.array(box) / dimensions, 0, 1), label)
            for score, box, label in zip(result["scores"].tolist(), result["boxes"].tolist(),
                                         result["text_labels"])
        ]

    def confirm_fixture(box):
        x1, y1, x2, y2 = box
        dx, dy = (x2-x1)*0.55, (y2-y1)*0.55
        left, top, right, bottom = np.clip([x1-dx, y1-dy, x2+dx, y2+dy], 0, 1)
        crop = image.crop((int(left*image.width), int(top*image.height),
                           int(right*image.width), int(bottom*image.height)))
        center_x = ((x1+x2)/2-left)/(right-left)
        center_y = ((y1+y2)/2-top)/(bottom-top)
        lamps, distractions = [], []
        for score, (a, b, c, d), name in predictions(crop, [
            "lamp", "light fixture", "potted plant", "hanging plant", "shower head", "kitchen utensils",
        ], 0.26):
            if a <= center_x <= c and b <= center_y <= d:
                (lamps if "lamp" in name or "light fixture" in name else distractions).append(score)
        return max(lamps, default=0) >= max(0.26, max(distractions, default=0))

    detections = sorted(predictions(image, FIXTURE_TYPES, 0.27), key=lambda item: item[0], reverse=True)
    fixtures = []
    for score, box, label in detections:
        x1, y1, x2, y2 = box
        width, height = x2 - x1, y2 - y1
        x, y = (x1 + x2) / 2, (y1 + y2) / 2
        if width < 0.009 or height < 0.004 or width > 0.65 or height > 0.85:
            continue
        if any(abs(x - f["x"]) < 0.45 * max(width, f["width"]) and
               abs(y - f["y"]) < 0.45 * max(height, f["height"]) for f in fixtures):
            continue
        if (score < 0.33 or "floor lamp" in label) and not confirm_fixture(box):
            continue
        name = next((kind[2:] for kind in FIXTURE_TYPES if kind[2:] in label), "Light fixture")
        fixtures.append(dict(name=name.capitalize(), x=x, y=y, width=width, height=height))
    strand_labels = ["string lights", "fairy lights", "hanging bulbs", "festoon lights",
                     "a string of light bulbs"]
    strands = sorted(predictions(image, strand_labels, 0.19, 0.19),
                     key=lambda item: item[0], reverse=True)
    for score, box, label in strands:
        if not any(term in label for term in ("string", "fairy", "festoon", "hanging bulbs")):
            continue
        x1, y1, x2, y2 = box
        width, height = x2 - x1, y2 - y1
        x, y = (x1 + x2) / 2, (y1 + y2) / 2
        if max(width, height) < 0.12 or width * height > 0.24:
            continue
        if any(abs(x - f["x"]) < 0.45 * max(width, f["width"]) and
               abs(y - f["y"]) < 0.45 * max(height, f["height"]) for f in fixtures):
            continue
        emitters = string_emitters(image, box)
        if len(emitters) < 4 and score < 0.30:
            continue
        fixtures.append(dict(name="String lights", x=x, y=y, width=width, height=height,
                             emitters=emitters))
    if not fixtures:
        raise RuntimeError("No fixtures detected. Try a photo where the light fixtures are clearly visible.")
    fixtures = sorted(fixtures[:12], key=lambda f: (f["y"], f["x"]))
    labels = [fixture["name"] for fixture in fixtures]
    for index, fixture in enumerate(fixtures):
        label = labels[index]
        if labels.count(label) > 1:
            fixture["name"] = f"{label} {labels[:index + 1].count(label)}"
    windows = [box.tolist() for _, box, label in predictions(image, ["window"], 0.39)
               if "window" in label and (box[2] - box[0]) * (box[3] - box[1]) > 0.02]
    return fixtures, windows


def looks_lit(image, fixtures):
    hsv = cv2.cvtColor(np.array(image), cv2.COLOR_RGB2HSV)
    height, width = hsv.shape[:2]
    for f in fixtures:
        if len(f.get("emitters", [])) >= 4:
            return True
        x, y = f["x"], f["y"]
        dx, dy = 0.37 * f["width"], 0.37 * f["height"]
        sample = hsv[int((y-dy)*height):int((y+dy)*height),
                     int((x-dx)*width):int((x+dx)*width)]
        if sample.size:
            hue, saturation, value = np.moveaxis(sample, -1, 0)
            glowing = (value > 240) & ((saturation < 42) | ((hue > 8) & (hue < 35)))
            if np.mean(glowing) > 0.055:
                return True
    return False


def edit_photo(image, source_on, executable, folder):
    input_path = folder / "source.png"
    output_path = folder / "edited.png"
    scale = 704 / max(image.size)
    width, height = (max(64, round(d * scale / 16) * 16) for d in image.size)
    image.resize((width, height), Image.Resampling.LANCZOS).save(input_path)
    change = (
        "Switch all electric lights off. Remove emitted glow from their bulbs and shades, "
        "including every tiny bulb along decorative string lights, and remove their warm bounce "
        "on nearby walls and furnishings. Show the opaque, unlit shades and unlit filaments. "
        "Keep the same time of day and the original view through the windows."
        if source_on else
        "Switch on the existing electric light fixtures, with softly glowing warm white bulbs "
        "and realistic light falling off gradually on nearby walls and furnishings."
    )
    subprocess.run([
        str(executable), "--model", "mlx-community/flux2-klein-4b-4bit",
        "--base-model", "flux2-klein-4b", "--image-paths", str(input_path),
        "--prompt", change + " Preserve the existing daylight, view, perspective, framing, "
        "fixture positions, furniture, layout, textures, and materials. Change illumination only.",
        "--width", str(width), "--height", str(height), "--steps", "4", "--seed", "42",
        "--compute-precision", "float16", "--output", str(output_path),
    ], check=True)
    with Image.open(output_path) as edited:
        return edited.convert("RGB").resize(image.size, Image.Resampling.LANCZOS)


def align(original, edited):
    original = np.array(original)
    edited = np.array(edited)
    sift = cv2.SIFT_create(nfeatures=3200)
    kp1, d1 = sift.detectAndCompute(cv2.cvtColor(original, cv2.COLOR_RGB2GRAY), None)
    kp2, d2 = sift.detectAndCompute(cv2.cvtColor(edited, cv2.COLOR_RGB2GRAY), None)
    if d1 is None or d2 is None or len(d1) < 2 or len(d2) < 2:
        raise RuntimeError("The generated image could not be aligned. Try a photo with more visible room detail.")
    pairs = cv2.BFMatcher().knnMatch(d2, d1, k=2)
    good = [pair[0] for pair in pairs if len(pair) == 2 and pair[0].distance < 0.75 * pair[1].distance]
    if len(good) < 12:
        raise RuntimeError("The generated image changed the room too much to align it.")
    transform, inliers = cv2.estimateAffinePartial2D(
        np.float32([kp2[m.queryIdx].pt for m in good]),
        np.float32([kp1[m.trainIdx].pt for m in good]),
        ransacReprojThreshold=4,
    )
    height, width = original.shape[:2]
    if (transform is None or inliers.sum() < 12 or
            np.max(abs(transform[:, :2] - np.eye(2))) > 0.1 or
            abs(transform[0, 2]) > 0.1 * width or abs(transform[1, 2]) > 0.1 * height):
        raise RuntimeError("The generated image changed the photo framing too much.")
    return cv2.warpAffine(edited, transform, (width, height), borderMode=cv2.BORDER_REFLECT)


def linear(rgb):
    value = rgb.astype(np.float32) / 255
    return np.where(value <= 0.04045, value / 12.92, ((value + 0.055) / 1.055)**2.4)


def srgb(value):
    value = np.clip(value, 0, 1)
    return np.uint8(np.round(255 * np.where(
        value <= 0.0031308, 12.92 * value, 1.055 * value**(1 / 2.4) - 0.055)))


def build_layers(original, edited, fixtures, windows, source_on, output):
    height, width = original.height, original.width
    x, y = np.meshgrid(np.linspace(0, 1, width, dtype=np.float32),
                       np.linspace(0, 1, height, dtype=np.float32))
    base = linear(np.array(original))
    luminance = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    # A bright filament or glowing shade needs a stronger correction than
    # surfaces inside the detector box, such as the ceiling above a pendant.
    source_luminance = base @ luminance
    bright = cv2.GaussianBlur(source_luminance, (0, 0), max(width, height) / 380)
    # Sample the main window's interior. Daylit rooms retain their daylight
    # when electric fixtures are switched off.
    is_night = False
    if windows:
        left, top, right, bottom = max(windows, key=lambda box: (box[2]-box[0]) * (box[3]-box[1]))
        center_x, center_y = (left+right)/2, (top+bottom)/2
        half_width, half_height = (right-left)*0.31, (bottom-top)*0.31
        window = source_luminance[int((center_y-half_height)*height):int((center_y+half_height)*height),
                                  int((center_x-half_width)*width):int((center_x+half_width)*width)]
        is_night = window.size > 0 and np.quantile(window, 0.65) < 0.21
    emission = np.clip((bright - 0.34) / 0.34, 0, 1)
    emission = emission * emission * (3 - 2 * emission)
    footprints, bulbs, extinction = [], [], []
    for f in fixtures:
        is_strand = "emitters" in f
        horizontal = max(0.055, min(0.20, 1.05 * f["width"]))
        vertical = max(0.08, min(0.20, 0.9 * f["height"]))
        direction = 0.08 if any(k in f["name"].lower() for k in ("ceiling", "chandelier", "pendant")) else 0.025
        core_x = max(0.014, f["width"] * 0.40)
        core_y = max(0.014, f["height"] * 0.34)
        bulb = np.exp(-0.5 * (((x-f["x"])/core_x)**2 + ((y-f["y"])/core_y)**2))
        spill = np.exp(-0.5 * (((x-f["x"])/horizontal)**2 +
                               ((y-f["y"]-direction)/vertical)**2))
        if is_strand and f["emitters"]:
            # This marker owns the entire strand, including small separated emitters.
            bulb = np.zeros_like(x)
            for px, py, radius in f["emitters"]:
                rx, ry = max(0.005, 2.7 * radius * min(width, height) / width), max(
                    0.004, 2.7 * radius * min(width, height) / height)
                spot = np.exp(-0.5 * (((x-px)/rx)**2 + ((y-py)/ry)**2))
                bulb = np.maximum(bulb, spot)
            spill *= 0.70
        if "table lamp" in f["name"].lower():
            # The shade also sends light below it onto the counter, furniture
            # and wall. Include that pool when the lamp is switched alone.
            below_shade = np.exp(-0.5 * (((x-f["x"])/(horizontal+0.05))**2 +
                                         ((y-f["y"]-0.13)/(vertical+0.05))**2))
            spill = spill + 1.7 * below_shade
        diffuse = np.exp(-0.5 * (((x-f["x"])/0.36)**2 + ((y-f["y"]-0.11)/0.38)**2))
        bulbs.append(bulb)
        # A fixture's own light controls its bright core. Nearby fixtures
        # can still light the surrounding surfaces when this fixture is off.
        footprints.append(5.0 * bulb + spill + (0.33 * diffuse if is_night else 0))
        extinction.append(np.maximum(0.86 * bulb * (1 if is_strand else emission),
                                     (0.14 if is_strand else 0.17) * np.minimum(spill, 1)))

    footprints = np.stack(footprints)
    weights = footprints / np.maximum(footprints.sum(axis=0), 1e-8)
    core = np.stack(bulbs)
    strongest_core = np.max(core, axis=0)
    anchors = core**8
    anchors /= np.maximum(anchors.sum(axis=0), 1e-8)
    for index, mask in enumerate(weights):
        mask = mask * (1 - strongest_core) + strongest_core * anchors[index]
        Image.fromarray(np.uint8(np.round(255 * mask))).save(output / f"mask-{index}.png")

    generated = linear(edited)
    # Extract a soft exposure/color change. Work from the original pixels so
    # the model's higher-frequency changes cannot replace the room's textures.
    sigma = max(width, height) / 310
    source_light = cv2.GaussianBlur(base, (0, 0), sigma)
    edited_light = cv2.GaussianBlur(generated, (0, 0), sigma)
    gain = (edited_light + 0.035) / (source_light + 0.035)
    gain = np.clip(gain, 0.10, 1) if source_on else np.clip(gain, 1, 9.0)
    neutral_gain = ((source_light + 0.035) * gain) @ luminance / ((source_light + 0.035) @ luminance)
    gain = 0.8 * neutral_gain[..., None] + 0.2 * gain
    if source_on:
        # Diffuse bounce may remain, but an off fixture cannot continue to emit.
        if is_night:
            # Use a smooth, low ambient exposure throughout the room. The
            # model supplies the broader falloff; fine fluctuations near
            # fixtures must not turn into dark patches.
            diffuse_gain = cv2.GaussianBlur(neutral_gain, (0, 0), max(width, height) / 23)
            gain = (0.22 + 0.18 * diffuse_gain)[..., None]
        gain = np.minimum(gain, 1 - np.max(extinction, axis=0)[..., None])
    relit = np.clip((base + 0.028) * gain - 0.028, 0, 1)
    coverage = np.ones_like(x) if source_on and is_night else np.clip(footprints.sum(axis=0) * 2.6, 0, 1)
    if windows:
        ambient = np.zeros((height, width), dtype=np.float32)
        for left, top, right, bottom in windows:
            if is_night:
                # Protect the exterior view, while letting the trim and wall
                # lose their electric spill along with the rest of the room.
                dx, dy = (right-left)*0.12, (bottom-top)*0.09
                left, top, right, bottom = left+dx, top+dy, right-dx, bottom-dy
            ambient[int(top*height):int(bottom*height), int(left*width):int(right*width)] = 1
        ambient = cv2.GaussianBlur(ambient, (0, 0), max(width, height) / 90)
        if is_night:
            ambient *= 1 - np.clip((bright - 0.075) / 0.19, 0, 1)
        coverage *= 1 - ambient * (1 - np.max(bulbs, axis=0))
    opposite = srgb(base + (relit - base) * coverage[..., None])
    original.save(output / ("on.jpg" if source_on else "off.jpg"), quality=96, subsampling=0)
    Image.fromarray(opposite).save(output / ("off.jpg" if source_on else "on.jpg"),
                                   quality=96, subsampling=0)


def load_photo(path):
    with Image.open(path) as source:
        image = source.convert("RGB")
    image.thumbnail((1440, 1440), Image.Resampling.LANCZOS)
    return image


def prepare(source, output, editor):
    output.mkdir(parents=True, exist_ok=True)
    manifest = output / "manifest.json"
    lock = editor.parent.parent.parent / "room-photo-processing.lock"
    with lock.open("a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        if manifest.exists():
            return
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            detection = folder / "detection.json"
            # End the detector process before FLUX loads to free Torch and its weights.
            subprocess.run([
                sys.executable, __file__, "--detect", str(source), str(detection)
            ], check=True)
            state = json.loads(detection.read_text())
            image = load_photo(source)
            edited = edit_photo(image, state["sourceOn"], editor, folder)
            build_layers(image, align(image, edited), state["fixtures"], state.pop("windows"),
                         state["sourceOn"], output)
        pending = manifest.with_suffix(".tmp")
        pending.write_text(json.dumps(state))
        pending.replace(manifest)


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--detect":
        image = load_photo(sys.argv[2])
        fixtures, windows = detect_room(image)
        Path(sys.argv[3]).write_text(json.dumps(dict(
            sourceOn=looks_lit(image, fixtures), fixtures=fixtures, windows=windows,
        )))
        return
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("editor", type=Path)
    args = parser.parse_args()
    prepare(args.source, args.output, args.editor)


if __name__ == "__main__":
    main()
