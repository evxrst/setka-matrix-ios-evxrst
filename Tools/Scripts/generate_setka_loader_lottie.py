#!/usr/bin/env python3
"""Generates setka_loader.json — Setka branded Lottie loader (4 parallel phases)."""

from __future__ import annotations

import json
import math
from pathlib import Path

OUTPUT = Path(__file__).resolve().parents[2] / "ElementX/Resources/Animations/setka_loader.json"

W, H = 512, 512
FPS = 30
DURATION = 3.8
FRAMES = int(round(DURATION * FPS))
CENTER = [256, 256, 0]
SETKA_RED = [0.737, 0.059, 0.059, 1]
WHITE = [1, 1, 1, 1]
BLACK = [0, 0, 0, 1]


def clamp(value: float, lower: float, upper: float) -> float:
    return max(lower, min(upper, value))


def smooth_step(edge0: float, edge1: float, x: float) -> float:
    if edge0 == edge1:
        return 1.0 if x >= edge1 else 0.0
    t = clamp((x - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - 2 * t)


def spring_overshoot(t: float) -> float:
    return t * 1.14 - 0.14 * math.sin(t * math.pi)


def ease_in_out(t: float) -> float:
    return 2 * t * t if t < 0.5 else 1 - pow(-2 * t + 2, 2) / 2


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def bez() -> dict:
    return {"x": [0.833], "y": [0.833]}, {"x": [0.167], "y": [0.167]}


def static_prop(value):
    return {"a": 0, "k": value}


def animated_prop(values: list[tuple[int, float | list]], hold: bool = False):
    """Build Lottie keyframes from (frame, value) pairs."""
    if len(values) == 1:
        return static_prop(values[0][1])

    keyframes = []
    i_bez, o_bez = bez()
    for index, (frame, value) in enumerate(values):
        keyframe = {"t": frame, "s": value if isinstance(value, list) else [value]}
        if index < len(values) - 1:
            keyframe["i"] = i_bez
            keyframe["o"] = o_bez
        if hold:
            keyframe["h"] = 1
        keyframes.append(keyframe)
    return {"a": 1, "k": keyframes}


def ellipse_shape(size: float, stroke: float, color: list, fill: list | None = None) -> dict:
    items = [
        {
            "ty": "el",
            "p": static_prop([0, 0]),
            "s": static_prop([size, size]),
            "d": 1,
        }
    ]
    if fill:
        items.append({"ty": "fl", "c": static_prop(fill), "o": static_prop(100), "r": 1})
    items.append(
        {
            "ty": "st",
            "c": static_prop(color),
            "o": static_prop(100),
            "w": static_prop(stroke),
            "lc": 2,
            "lj": 2,
        }
    )
    items.append(
        {
            "ty": "tr",
            "p": static_prop([0, 0]),
            "a": static_prop([0, 0]),
            "s": static_prop([100, 100]),
            "r": static_prop(0),
            "o": static_prop(100),
            "sk": static_prop(0),
            "sa": static_prop(0),
        }
    )
    return {"ty": "gr", "nm": "Ellipse", "it": items, "np": 3 if fill else 2}


def circle_fill(size: float, color: list) -> dict:
    return {
        "ty": "gr",
        "nm": "Fill",
        "it": [
            {"ty": "el", "p": static_prop([0, 0]), "s": static_prop([size, size]), "d": 1},
            {"ty": "fl", "c": static_prop(color), "o": static_prop(100), "r": 1},
            {
                "ty": "tr",
                "p": static_prop([0, 0]),
                "a": static_prop([0, 0]),
                "s": static_prop([100, 100]),
                "r": static_prop(0),
                "o": static_prop(100),
                "sk": static_prop(0),
                "sa": static_prop(0),
            },
        ],
        "np": 2,
    }


def transform_group(shapes: list, name: str) -> dict:
    return {"ty": "gr", "nm": name, "it": shapes + [
        {
            "ty": "tr",
            "p": static_prop([0, 0]),
            "a": static_prop([0, 0]),
            "s": static_prop([100, 100]),
            "r": static_prop(0),
            "o": static_prop(100),
            "sk": static_prop(0),
            "sa": static_prop(0),
        }
    ], "np": len(shapes) + 1}


def letter_c_shapes(outer: float, inner: float) -> list[dict]:
    """Thick C built from two partial annuli (white body + red accent)."""
    gap_start = math.radians(250)
    gap_end = math.radians(350)

    def arc_points(radius: float, start: float, end: float, steps: int = 24):
        vertices = []
        in_tangents = []
        out_tangents = []
        for step in range(steps + 1):
            t = step / steps
            angle = start + (end - start) * t
            x = math.cos(angle) * radius
            y = math.sin(angle) * radius
            vertices.append([x, y])
            handle = 0.55 * radius * 0.15
            in_tangents.append([-math.sin(angle) * handle, math.cos(angle) * handle])
            out_tangents.append([math.sin(angle) * handle, -math.cos(angle) * handle])
        return vertices, in_tangents, out_tangents

    def shape_path(outer_r, inner_r, start, end, color):
        outer_v, outer_i, outer_o = arc_points(outer_r, start, end)
        inner_v, inner_i, inner_o = arc_points(inner_r, end, start)
        inner_v.reverse()
        inner_i.reverse()
        inner_o.reverse()
        inner_i, inner_o = inner_o, inner_i
        vertices = outer_v + inner_v
        in_t = outer_i + inner_i
        out_t = outer_o + inner_o
        return {
            "ty": "sh",
            "nm": "C Path",
            "ks": static_prop({"i": in_t, "o": out_t, "v": vertices, "c": True}),
        }, {"ty": "fl", "c": static_prop(color), "o": static_prop(100), "r": 1}

    # Sweep the long way around (350° → 250°+360°) so the C is an open ring, not a 100° slice.
    white_path, white_fill = shape_path(outer, inner, gap_end, gap_start + 2 * math.pi, WHITE)
    red_path, red_fill = shape_path(outer, inner, math.radians(120), gap_start, SETKA_RED)
    return [transform_group([white_path, white_fill], "C White"), transform_group([red_path, red_fill], "C Red")]


def icon_person() -> dict:
    return transform_group([
        {"ty": "el", "p": static_prop([0, -8]), "s": static_prop([16, 16]), "d": 1},
        {"ty": "fl", "c": static_prop(SETKA_RED), "o": static_prop(100), "r": 1},
        {
            "ty": "rc",
            "p": static_prop([0, 10]),
            "s": static_prop([22, 14]),
            "r": static_prop(6),
            "d": 1,
        },
        {"ty": "fl", "c": static_prop(SETKA_RED), "o": static_prop(100), "r": 1},
    ], "Person")


def icon_phone() -> dict:
    return transform_group([
        {
            "ty": "rc",
            "p": static_prop([0, 0]),
            "s": static_prop([18, 28]),
            "r": static_prop(5),
            "d": 1,
        },
        {"ty": "fl", "c": static_prop(SETKA_RED), "o": static_prop(100), "r": 1},
    ], "Phone")


def icon_lock(samples: list[dict]) -> dict:
    shackle = {
        "ty": "gr",
        "nm": "Animated Shackle",
        "it": [
            {
                "ty": "rc",
                "p": static_prop([0, -6]),
                "s": static_prop([18, 14]),
                "r": static_prop(4),
                "d": 1,
            },
            {"ty": "fl", "c": static_prop(SETKA_RED), "o": static_prop(100), "r": 1},
            {
                "ty": "tr",
                "p": static_prop([0, 0]),
                "a": static_prop([0, 4]),
                "s": static_prop([100, 100]),
                "r": animated_prop(keyframes_from_samples(samples, "lock_shackle")),
                "o": static_prop(100),
                "sk": static_prop(0),
                "sa": static_prop(0),
            },
        ],
        "np": 3,
    }
    return transform_group([
        shackle,
        {
            "ty": "rc",
            "p": static_prop([0, 8]),
            "s": static_prop([22, 18]),
            "r": static_prop(3),
            "d": 1,
        },
        {"ty": "fl", "c": static_prop(SETKA_RED), "o": static_prop(100), "r": 1},
    ], "Lock")


def sample_timeline() -> list[dict]:
    samples = []
    for frame in range(FRAMES + 1):
        progress = (frame / FRAMES) if FRAMES else 0
        spread = smooth_step(0.24, 0.40, progress)
        reset = smooth_step(0.72, 0.96, progress)

        tilt_phase = smooth_step(0, 0.09, progress)
        tilt = 45 * spring_overshoot(tilt_phase)
        spin_phase = smooth_step(0.07, 0.30, progress)
        spin = -1080 * ease_in_out(spin_phase)
        softness = 0.30
        damp = 1 - spread * 0.85
        sx = 100 * (1 + math.sin(progress * math.pi * 10) * softness * 0.07 * damp)
        sy = 100 * (1 - math.cos(progress * math.pi * 7) * softness * 0.05 * damp)
        letter_scale = (lerp(100, 55, spread) + reset * 45) * (sx / 100)
        letter_sy = letter_scale * (sy / max(sx, 0.01))
        letter_opacity = clamp(1 - spread * 0.92 + reset * 0.92, 0, 1) * 100

        inner_absorb = smooth_step(0.30, 0.42, progress) * (1 - reset)
        inner_reveal = clamp(spread * 1.2 - inner_absorb, 0, 1)
        inner_size = lerp(26, 44, inner_reveal) * 4.4
        glitch = progress > 0.10 and progress < 0.34
        jitter_x = ((frame % 4) - 1.5) * 2.2 if glitch else 0
        jitter_y = (((frame // 2) % 4) - 1.5) * 2.0 if glitch else 0

        middle_absorb = smooth_step(0.46, 0.58, progress) * (1 - reset)
        middle_reveal = clamp(spread * 1.1 - middle_absorb, 0, 1)
        middle_size = lerp(30, 66, middle_reveal) * 4.4
        middle_spin = -progress * 360 * 3.4
        middle_radius = middle_size / 2
        middle_angle = math.radians(122 + middle_spin)
        phone_wobble = math.sin(progress * math.pi * 14) * 16

        outer_absorb = smooth_step(0.58, 0.72, progress) * (1 - reset)
        outer_reveal = clamp(spread * 1.05 - outer_absorb, 0, 1)
        outer_size = lerp(34, 88, outer_reveal) * 4.4
        outer_spin = progress * 360 * 4.2
        outer_radius = outer_size / 2
        outer_angle = math.radians(-55 + outer_spin)
        unlock = smooth_step(0.50, 0.62, progress) * (1 - smooth_step(0.62, 0.70, progress))
        lock_open_amount = smooth_step(0.50, 0.62, progress) * (1 - smooth_step(0.62, 0.70, progress))
        lock_close = outer_absorb
        lock_shackle = -28 * lock_open_amount * (1 - lock_close)
        lock_wobble = math.sin(unlock * math.pi * 6) * 8 if unlock > 0 else 0

        samples.append(
            {
                "frame": frame,
                "letter_r": tilt + spin,
                "letter_sx": letter_scale,
                "letter_sy": letter_sy,
                "letter_o": letter_opacity,
                "inner_x": jitter_x,
                "inner_y": jitter_y,
                "inner_s": inner_size,
                "inner_o": inner_reveal * (75 if glitch else 95),
                "middle_r": middle_spin,
                "middle_s": middle_size,
                "middle_o": middle_reveal * 95,
                "phone_x": math.cos(middle_angle) * middle_radius,
                "phone_y": math.sin(middle_angle) * middle_radius,
                "phone_r": middle_spin + phone_wobble,
                "outer_r": outer_spin,
                "outer_s": outer_size,
                "outer_o": outer_reveal * 95,
                "lock_x": math.cos(outer_angle) * outer_radius,
                "lock_y": math.sin(outer_angle) * outer_radius,
                "lock_r": outer_spin + lock_wobble,
                "lock_shackle": lock_shackle,
            }
        )
    return samples


def keyframes_from_samples(samples: list[dict], key: str, every: int = 2):
    values = []
    for sample in samples[::every]:
        values.append((sample["frame"], sample[key]))
    if samples[-1]["frame"] not in [v[0] for v in values]:
        values.append((samples[-1]["frame"], samples[-1][key]))
    return values


def shape_layer(
    name: str,
    index: int,
    shapes: list,
    position= CENTER,
    anchor= CENTER,
    rotation_key: str | None = None,
    scale_key: str | None = None,
    opacity_key: str | None = None,
    position_keys: tuple[str, str] | None = None,
    parent: int | None = None,
    samples: list[dict] | None = None,
) -> dict:
    assert samples is not None
    transform: dict = {
        "o": animated_prop(keyframes_from_samples(samples, opacity_key)) if opacity_key else static_prop(100),
        "r": animated_prop(keyframes_from_samples(samples, rotation_key)) if rotation_key else static_prop(0),
        "p": static_prop(position),
        "a": static_prop(anchor),
        "s": animated_prop([(s["frame"], [s[scale_key], s[scale_key]]) for s in samples[::2]] + [(samples[-1]["frame"], [samples[-1][scale_key], samples[-1][scale_key]])]) if scale_key else static_prop([100, 100]),
        "sk": static_prop(0),
        "sa": static_prop(0),
    }
    if position_keys:
        xs = keyframes_from_samples(samples, position_keys[0], every=1)
        ys = keyframes_from_samples(samples, position_keys[1], every=1)
        merged = []
        y_map = {f: v for f, v in ys}
        for frame, x in xs:
            base_x, base_y = position[0], position[1]
            merged.append((frame, [base_x + x, base_y + y_map.get(frame, 0), 0]))
        transform["p"] = animated_prop(merged)

    layer = {
        "ddd": 0,
        "ind": index,
        "ty": 4,
        "nm": name,
        "sr": 1,
        "ks": transform,
        "ao": 0,
        "shapes": shapes,
        "ip": 0,
        "op": FRAMES,
        "st": 0,
        "bm": 0,
    }
    if parent is not None:
        layer["parent"] = parent
    return layer


def null_layer(name: str, index: int, rotation_key: str, opacity_key: str, samples: list[dict], parent: int | None = None) -> dict:
    layer = {
        "ddd": 0,
        "ind": index,
        "ty": 3,
        "nm": name,
        "sr": 1,
        "ks": {
            "o": animated_prop(keyframes_from_samples(samples, opacity_key)),
            "r": animated_prop(keyframes_from_samples(samples, rotation_key)),
            "p": static_prop(CENTER),
            "a": static_prop(CENTER),
            "s": static_prop([100, 100]),
            "sk": static_prop(0),
            "sa": static_prop(0),
        },
        "ao": 0,
        "ip": 0,
        "op": FRAMES,
        "st": 0,
        "bm": 0,
    }
    if parent is not None:
        layer["parent"] = parent
    return layer


def build_animation() -> dict:
    samples = sample_timeline()

    # Layer indices (higher ind = drawn later / on top in AE export; lottie renders backwards)
    bg_index = 1
    outer_ring_index = 2
    lock_holder_index = 3
    middle_ring_index = 4
    phone_index = 5
    inner_ring_index = 6
    letter_index = 7

    lock_shapes = icon_lock(samples)

    layers = [
        shape_layer(
            "Background",
            bg_index,
            [circle_fill(520, BLACK)],
            samples=samples,
        ),
        shape_layer(
            "Outer Ring",
            outer_ring_index,
            [ellipse_shape(100, 8, SETKA_RED)],
            rotation_key="outer_r",
            scale_key="outer_s",
            opacity_key="outer_o",
            samples=samples,
        ),
        shape_layer(
            "Lock",
            lock_holder_index,
            [lock_shapes],
            rotation_key="lock_r",
            opacity_key="outer_o",
            position_keys=("lock_x", "lock_y"),
            samples=samples,
        ),
        shape_layer(
            "Middle Ring",
            middle_ring_index,
            [ellipse_shape(100, 7, SETKA_RED)],
            rotation_key="middle_r",
            scale_key="middle_s",
            opacity_key="middle_o",
            samples=samples,
        ),
        shape_layer(
            "Phone",
            phone_index,
            [icon_phone()],
            rotation_key="phone_r",
            opacity_key="middle_o",
            position_keys=("phone_x", "phone_y"),
            samples=samples,
        ),
        shape_layer(
            "Inner Ring",
            inner_ring_index,
            [ellipse_shape(100, 6, SETKA_RED)],
            scale_key="inner_s",
            opacity_key="inner_o",
            position_keys=("inner_x", "inner_y"),
            samples=samples,
        ),
        shape_layer(
            "Letter C",
            letter_index,
            letter_c_shapes(84, 46),
            rotation_key="letter_r",
            opacity_key="letter_o",
            samples=samples,
        ),
    ]

    # Fix letter C scale separately (sx/sy)
    letter_layer = layers[-1]
    letter_layer["ks"]["s"] = {
        "a": 1,
        "k": [
            {
                "t": sample["frame"],
                "s": [sample["letter_sx"], sample["letter_sy"]],
                **({"i": bez()[0], "o": bez()[1]} if index < len(samples[::2]) - 1 else {}),
            }
            for index, sample in enumerate(samples[::2])
        ],
    }

    # Lottie draws the first layer on top — reverse so background sits behind the logo.
    layers.reverse()

    return {
        "v": "5.7.4",
        "fr": FPS,
        "ip": 0,
        "op": FRAMES,
        "w": W,
        "h": H,
        "nm": "Setka Loader",
        "ddd": 0,
        "assets": [],
        "layers": layers,
        "markers": [],
    }


def main() -> None:
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    animation = build_animation()
    OUTPUT.write_text(json.dumps(animation, separators=(",", ":")), encoding="utf-8")
    print(f"Wrote {OUTPUT} ({OUTPUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
