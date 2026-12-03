#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Offline foreground subject extractor for MacLock Depth Effect (Clock behind subject).
Uses OpenCV GrabCut + morphological refinement + feathered alpha, cached by SHA1.
"""

import hashlib
import os
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image


def extract_subject(img_path: str) -> str:
    src = Path(img_path).expanduser().resolve()
    if not src.is_file():
        return ""

    cache_dir = Path.home() / ".cache" / "maclock"
    cache_dir.mkdir(parents=True, exist_ok=True)

    st = src.stat()
    key = hashlib.sha1(f"{src}:{st.st_size}:{int(st.st_mtime)}".encode("utf-8")).hexdigest()[:12]
    out_path = cache_dir / f"depth_{key}.png"
    if out_path.is_file() and out_path.stat().st_size > 0:
        return str(out_path)

    with Image.open(src) as pil_img:
        rgb_full = pil_img.convert("RGB")
        orig_w, orig_h = rgb_full.size

        max_side = 1024
        scale = min(1.0, max_side / float(max(orig_w, orig_h)))
        sw = max(64, int(orig_w * scale))
        sh = max(64, int(orig_h * scale))
        rgb_small = rgb_full.resize((sw, sh), Image.Resampling.LANCZOS)

        bgr = cv2.cvtColor(np.array(rgb_small), cv2.COLOR_RGB2BGR)
        mask = np.zeros((sh, sw), np.uint8)
        bgd_model = np.zeros((1, 65), np.float64)
        fgd_model = np.zeros((1, 65), np.float64)

        # Smart upper-center portrait/subject prior
        rx = max(1, int(sw * 0.12))
        ry = max(1, int(sh * 0.08))
        rw = max(16, int(sw * 0.76))
        rh = max(16, int(sh * 0.90))
        rect = (rx, ry, min(rw, sw - rx - 1), min(rh, sh - ry - 1))

        cv2.grabCut(bgr, mask, rect, bgd_model, fgd_model, 5, cv2.GC_INIT_WITH_RECT)

        fg = np.where((mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD), 255, 0).astype(np.uint8)

        # Clean binary mask
        kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7))
        fg = cv2.morphologyEx(fg, cv2.MORPH_CLOSE, kernel, iterations=2)
        fg = cv2.morphologyEx(fg, cv2.MORPH_OPEN, kernel, iterations=1)

        # Soft feathered edge
        fg = cv2.GaussianBlur(fg, (9, 9), 0)

        # Upscale alpha back to original wallpaper dimensions
        alpha_full = cv2.resize(fg, (orig_w, orig_h), interpolation=cv2.INTER_LINEAR)
        rgba = np.dstack([np.array(rgb_full), alpha_full])
        Image.fromarray(rgba, mode="RGBA").save(out_path, format="PNG", optimize=True)

    return str(out_path)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(1)
    result = extract_subject(sys.argv[1])
    if result:
        print(result)
