# /// script
# dependencies = ["numpy", "pillow", "scipy", "opencv-python-headless"]
# ///
"""Prepare the generated white-background sheets with `uv run Scripts/prepare-hd-sprites.py`."""
import argparse
import json
from pathlib import Path

import numpy as np
import cv2
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from scipy.signal import savgol_filter


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Resources" / "NaiwaHD" / "Source"
DESTINATION = ROOT / "Resources" / "Naiwa"
CELL = (384, 416)
BASELINE = 400
STANDING_HEIGHT = 368
SOURCES = {
    "walk": "naiwa-walk-face-angle-white.png",
    "idle": "naiwa-idle-white.png",
    "look-around": "naiwa-look-around-white.png",
    "point-file": "naiwa-point-file-tilt45-white.png",
    "eat": "naiwa-eat-cheeks-white.png",
    "squat": "naiwa-squat-white.png",
    "laugh": "naiwa-laugh-original-matched-white.png",
    "run": "naiwa-run-arms-white.png",
}


def remove_white(image):
    rgb = np.asarray(image.convert("RGB"), dtype=np.float32)
    distance = 255 - rgb.min(axis=2)
    # White matte coverage is estimated only along the silhouette. The cream belly
    # and highlights inside the connected character remain opaque.
    solid = distance > 40
    labels, _ = ndimage.label(solid)
    counts = np.bincount(labels.ravel())
    counts[0] = 0
    body = labels == counts.argmax()
    body = ndimage.binary_fill_holes(body)
    edge = ndimage.binary_dilation(body, iterations=2) & ~body
    alpha = body.astype(np.float32)
    alpha[edge] = np.clip(distance[edge] / 40, 0, 1)
    alpha[alpha < 0.05] = 0
    # Remove the white contribution from partly covered edge pixels.
    foreground = (rgb - 255 * (1 - alpha[..., None])) / np.maximum(alpha[..., None], 0.001)
    rgba = np.dstack((np.clip(foreground, 0, 255), alpha * 255)).astype(np.uint8)
    rgba[alpha == 0] = 0
    return Image.fromarray(rgba)


def body_anchor(frame):
    silhouette = np.asarray(frame)[:, :, 3] > 128
    yy, _ = np.where(silhouette)
    if not len(yy):
        raise ValueError("Cannot identify the character for motion stabilization")
    top = yy.min()
    # The crown stays rigid during blinking, chewing and pointing. Belly texture
    # and hand occlusion change shape and are unsuitable as registration points.
    _, xx = np.where(silhouette[top + 8:top + 60])
    return np.array([xx.mean(), float(top)])


def stabilize_frames(name, frames):
    centers = np.array([body_anchor(frame) for frame in frames])
    if name in ("squat", "laugh", "point-file"):
        # Preserve the deliberate crouch, laughter bend, and turn toward the user.
        window = 7 if name == "squat" else 9
        targets = savgol_filter(centers, window_length=window, polyorder=2, axis=0)
        if name == "point-file":
            # Ease into the final held pose instead of snapping at the end.
            hold = np.median(centers[10:], axis=0)
            blend = np.clip((np.arange(len(frames)) - 6) / 6, 0, 1)
            blend = blend * blend * (3 - 2 * blend)
            targets += (hold - targets) * blend[:, None]
    else:
        # Locomotion across the desktop is supplied by the application. These
        # in-place frames articulate the limbs around one stable body anchor.
        targets = np.tile(np.median(centers, axis=0), (len(frames), 1))

    stable = []
    for frame, center, target in zip(frames, centers, targets):
        dx, dy = target - center
        pixels = np.asarray(frame, dtype=np.float32) / 255
        pixels[:, :, :3] *= pixels[:, :, 3:4]
        shifted = ndimage.shift(pixels, (dy, dx, 0), order=1, mode="constant", cval=0, prefilter=False)
        shifted[:, :, :3] /= np.maximum(shifted[:, :, 3:4], 0.001)
        shifted[shifted[:, :, 3] < 0.02] = 0
        stable.append(Image.fromarray(np.clip(shifted * 255, 0, 255).astype(np.uint8)))
    before = np.max(np.abs(np.diff(centers, n=2, axis=0)))
    after_centers = np.array([body_anchor(frame) for frame in stable])
    after = np.max(np.abs(np.diff(after_centers, n=2, axis=0)))
    print(f"  body anchor acceleration: {before:.2f} -> {after:.2f} pixels/frame²")
    return stable


def premultiplied(frame):
    pixels = np.asarray(frame, dtype=np.float32) / 255
    pixels[:, :, :3] *= pixels[:, :, 3:4]
    return pixels


def rgba_image(pixels):
    pixels = pixels.copy()
    pixels[:, :, :3] /= np.maximum(pixels[:, :, 3:4], 0.001)
    pixels[pixels[:, :, 3] < 0.02] = 0
    return Image.fromarray(np.clip(pixels * 255, 0, 255).astype(np.uint8))


def pin_standing_feet(frames):
    y, x = np.indices((CELL[1], CELL[0]), dtype=np.float32)
    # Correct the lower silhouette progressively, preserving head and hand poses.
    weight = np.clip((y - 275) / 90, 0, 1)
    weight = weight * weight * (3 - 2 * weight)
    corrected = []
    for frame in frames:
        pixels = premultiplied(frame)
        ys, xs = np.where(pixels[:, :, 3] > 0.5)
        bottom = int(ys.max())
        center = float(xs[ys >= bottom - 35].mean())
        mapped = cv2.remap(
            pixels, x + weight * (center - CELL[0] / 2),
            y + weight * (bottom - BASELINE), cv2.INTER_LINEAR,
            borderMode=cv2.BORDER_CONSTANT)
        corrected.append(rgba_image(mapped))
    return corrected


def stabilize_locomotion(frames):
    reference = np.asarray(frames[0], dtype=np.float32) / 255
    rgb, alpha = reference[:, :, :3], reference[:, :, 3]
    y, x = np.indices(alpha.shape, dtype=np.float32)
    top = np.where(alpha > 0.5)[0].min()
    cream = ((alpha > 0.8) & (rgb[:, :, 1] > 0.55) & (rgb[:, :, 2] > 0.4)
             & (rgb[:, :, 2] > rgb[:, :, 1] * 0.7))
    mask = (((alpha > 0.5) & (y < top + 130)) | cream).astype(np.uint8)
    mask = cv2.dilate(mask, np.ones((17, 17), np.uint8))
    mask[y > 310] = 0
    hands = ((rgb[:, :, 0] > rgb[:, :, 1] * 1.1) & (rgb[:, :, 1] < 0.55) & (y > 160))
    mask[cv2.dilate(hands.astype(np.uint8), np.ones((15, 15), np.uint8)) > 0] = 0
    template = cv2.cvtColor(premultiplied(frames[0])[:, :, :3], cv2.COLOR_RGB2GRAY)
    # Correct camera/torso scale and angle without pinning the articulated feet.
    weight = np.clip((400 - y) / 100, 0, 1)
    weight = weight * weight * (3 - 2 * weight)
    corrected = []
    for frame in frames:
        pixels = premultiplied(frame)
        gray = cv2.cvtColor(pixels[:, :, :3], cv2.COLOR_RGB2GRAY)
        _, matrix = cv2.findTransformECC(
            template, gray, np.eye(2, 3, dtype=np.float32), cv2.MOTION_AFFINE,
            (cv2.TERM_CRITERIA_COUNT | cv2.TERM_CRITERIA_EPS, 80, 1e-5), mask, 5)
        singular_values = np.linalg.svd(matrix[:, :2])[1]
        if singular_values.min() < 0.85 or singular_values.max() > 1.15:
            raise ValueError("Locomotion registration exceeded the permitted scale range")
        source_x = matrix[0, 0] * x + matrix[0, 1] * y + matrix[0, 2]
        source_y = matrix[1, 0] * x + matrix[1, 1] * y + matrix[1, 2]
        mapped = cv2.remap(pixels, x + (source_x - x) * weight,
                           y + (source_y - y) * weight, cv2.INTER_LINEAR,
                           borderMode=cv2.BORDER_CONSTANT)
        corrected.append(rgba_image(mapped))
    return corrected


def normalize_action_scale(name, frames):
    """One uniform scale per action; never resize individual articulated poses."""
    references = {"squat": [0, 15], "laugh": [0, 1], "point-file": [0, 1, 2, 3]}.get(name, range(len(frames)))
    heights = []
    for index in references:
        ys = np.where(np.asarray(frames[index])[:, :, 3] > 128)[0]
        heights.append(int(ys.max() - ys.min() + 1))
    factor = STANDING_HEIGHT / float(np.median(heights))
    # Keep the common ground and horizontal pivot fixed when changing scale.
    matrix = np.array([[factor, 0, CELL[0] / 2 * (1 - factor)],
                       [0, factor, BASELINE * (1 - factor)]], dtype=np.float32)
    result = [rgba_image(cv2.warpAffine(premultiplied(frame), matrix, CELL,
                                      flags=cv2.INTER_LINEAR,
                                      borderMode=cv2.BORDER_CONSTANT)) for frame in frames]
    print(f"  standing scale: {np.median(heights):.1f} -> {STANDING_HEIGHT}px (one factor {factor:.5f})")
    return result


def prepare_action(name, filename):
    source = Image.open(SOURCE / filename).convert("RGB")
    frames = []
    source_columns = 5 if name == "laugh" else 4
    source_rows = 5 if name == "laugh" else (2 if name == "walk" else 4)
    for index in range(source_columns * source_rows):
        column, row = index % source_columns, index // source_columns
        box = (round(column * source.width / source_columns), round(row * source.height / source_rows),
               round((column + 1) * source.width / source_columns), round((row + 1) * source.height / source_rows))
        frames.append(remove_white(source.crop(box)))

    boxes = [frame.getbbox() for frame in frames]
    if any(box is None for box in boxes):
        raise ValueError(f"Empty character frame in {name}")
    standing = {"laugh": [0, 1], "squat": [0, 1, 14, 15], "point-file": [0, 1, 2, 3]}.get(name, range(len(frames)))
    height = np.median([boxes[index][3] - boxes[index][1] for index in standing])
    scale = STANDING_HEIGHT / height
    # The lower torso remains centered when the arm points or the feet stride.
    # Apply one horizontal offset to the complete action.
    torso_centers = []
    for frame, box in zip(frames, boxes):
        height = box[3] - box[1]
        torso = np.asarray(frame)[round(box[1] + height * 0.60):round(box[1] + height * 0.75), :, 3] > 128
        torso_centers.append(np.where(torso)[1].mean())
    anchor = float(np.median(torso_centers))
    # Leave breathing room for the fingertip and tail in the widest pose.
    left = max(anchor - box[0] for box in boxes)
    right = max(box[2] - anchor for box in boxes)
    scale = min(scale, (CELL[0] - 20) / (left + right))
    center = min(max(CELL[0] / 2, 10 + left * scale), CELL[0] - 10 - right * scale)

    prepared = []
    for index, (frame, box) in enumerate(zip(frames, boxes)):
        canvas = Image.new("RGBA", CELL)
        resized = frame.resize((round(frame.width * scale), round(frame.height * scale)), Image.Resampling.LANCZOS)
        x = round(center - anchor * scale)
        y = round(BASELINE - box[3] * scale)
        canvas.alpha_composite(resized, (x, y))
        # The look-around reference looks left. The file is on the frog's right.
        if name == "look-around":
            canvas = canvas.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        prepared.append(canvas)

    # Raised hands and intentional head tilts make the crown unsuitable for
    # registration. Keep the planted feet fixed and preserve head articulation.
    if name not in ("laugh", "point-file"):
        prepared = stabilize_frames(name, prepared)
    if name == "run":
        prepared = stabilize_locomotion(prepared)
    elif name != "walk":
        prepared = pin_standing_feet(prepared)
    prepared = normalize_action_scale(name, prepared)
    columns = source_columns
    rows = len(prepared) // columns
    sheet = Image.new("RGBA", (CELL[0] * columns, CELL[1] * rows))
    for index, frame in enumerate(prepared):
        sheet.alpha_composite(frame, ((index % columns) * CELL[0], (index // columns) * CELL[1]))
    output = DESTINATION / f"naiwa-{name}.png"
    sheet.save(output, optimize=True)
    print(f"{name}: {len(prepared)} frames, {CELL[0]}x{CELL[1]}, scale {scale:.3f}")
    return prepared


def preview(actions):
    labels = ["行走", "待机", "张望", "正视指向", "鼓腮咀嚼", "蹲伏", "捧腹大笑", "跑开"]
    font = ImageFont.truetype("/System/Library/Fonts/STHeiti Medium.ttc", 19)
    rendered = []
    for index in range(32):
        canvas = Image.new("RGB", (800, 540), "#dbe2e8")
        draw = ImageDraw.Draw(canvas)
        for number, ((name, frames), label) in enumerate(zip(actions.items(), labels)):
            x, y = number % 4 * 200, number // 4 * 270
            draw.rounded_rectangle((x + 5, y + 5, x + 195, y + 265), 12, fill="#eef2f5")
            draw.text((x + 100, y + 22), label, anchor="mm", font=font, fill="#253744")
            frame = frames[index * len(frames) // 32].resize((192, 208), Image.Resampling.LANCZOS)
            canvas.paste(frame, (x + 4, y + 48), frame)
        rendered.append(canvas)
    output = ROOT / "Output"
    output.mkdir(exist_ok=True)
    rendered[10].save(output / "NaiwaHD-preview.png")
    rendered[0].save(output / "NaiwaHD-preview.gif", save_all=True, append_images=rendered[1:],
                     duration=42, loop=0, disposal=2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", action="store_true", help="Also generate the review GIF and contact sheet")
    args = parser.parse_args()
    cv2.setNumThreads(2)
    actions = {name: prepare_action(name, filename) for name, filename in SOURCES.items()}
    if args.preview:
        preview(actions)
    metadata = {"cellWidth": CELL[0], "cellHeight": CELL[1], "rows": 4,
                "actions": {name: {"frames": len(frames), "columns": 5 if name == "laugh" else 4, "rows": 5 if name == "laugh" else len(frames) // 4}
                            for name, frames in actions.items()},
                "background": "transparent", "bodyAnchor": "crown",
                "locomotion": "affine torso registration with articulated feet"}
    (ROOT / "Resources" / "NaiwaHD" / "prepared-layout.json").write_text(json.dumps(metadata, indent=2) + "\n")


if __name__ == "__main__":
    main()
