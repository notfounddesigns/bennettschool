// Face detection with the "pico" method: a cascade of small decision trees
// that compare pairs of pixel intensities. It runs in plain JavaScript in a
// few milliseconds on a punch photo and needs nothing outside this function,
// so no photo ever leaves the project.
//
// Ported from pico.js, (c) 2018 Nenad Markuš, MIT licence
// (https://github.com/nenadmarkus/picojs). The face cascade
// (public/models/facefinder) comes from the same author's
// https://github.com/nenadmarkus/pico.

export interface GrayImage {
  /** One byte of brightness per pixel, row by row. */
  pixels: Uint8Array;
  width: number;
  height: number;
}

export interface Detection {
  /** Centre row, centre column and diameter, in pixels of the image given. */
  row: number;
  col: number;
  size: number;
  /** Confidence: the summed score of the overlapping raw detections. */
  score: number;
}

type Classifier = (r: number, c: number, s: number, pixels: Uint8Array, ldim: number) => number;

export function unpackCascade(bytes: Uint8Array): Classifier {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let p = 8; // the first 8 bytes are a header pico.js also skips
  const depth = view.getInt32(p, true); p += 4;
  const trees = view.getInt32(p, true); p += 4;
  const leaves = 1 << depth;

  const codes = new Int8Array(trees * 4 * leaves);
  const predictions = new Float32Array(trees * leaves);
  const thresholds = new Float32Array(trees);
  for (let t = 0; t < trees; t++) {
    // Each tree stores 4 bytes per inner node; node 0 is unused.
    for (let i = 0; i < 4 * leaves - 4; i++) codes[t * 4 * leaves + 4 + i] = view.getInt8(p + i);
    p += 4 * leaves - 4;
    for (let i = 0; i < leaves; i++) { predictions[t * leaves + i] = view.getFloat32(p, true); p += 4; }
    thresholds[t] = view.getFloat32(p, true); p += 4;
  }

  return (r, c, s, pixels, ldim) => {
    r = 256 * r;
    c = 256 * c;
    let root = 0;
    let o = 0;
    for (let t = 0; t < trees; t++) {
      let idx = 1;
      for (let d = 0; d < depth; d++) {
        const a = pixels[((r + codes[root + 4 * idx] * s) >> 8) * ldim + ((c + codes[root + 4 * idx + 1] * s) >> 8)];
        const b = pixels[((r + codes[root + 4 * idx + 2] * s) >> 8) * ldim + ((c + codes[root + 4 * idx + 3] * s) >> 8)];
        idx = 2 * idx + (a <= b ? 1 : 0);
      }
      o += predictions[leaves * t + idx - leaves];
      if (o <= thresholds[t]) return -1;
      root += 4 * leaves;
    }
    return o - thresholds[trees - 1];
  };
}

function overlap(a: Detection, b: Detection): number {
  const top = Math.max(a.row - a.size / 2, b.row - b.size / 2);
  const bottom = Math.min(a.row + a.size / 2, b.row + b.size / 2);
  const left = Math.max(a.col - a.size / 2, b.col - b.size / 2);
  const right = Math.min(a.col + a.size / 2, b.col + b.size / 2);
  const shared = Math.max(0, bottom - top) * Math.max(0, right - left);
  return shared / (a.size * a.size + b.size * b.size - shared);
}

/**
 * Every face-like region in the image, strongest first. Overlapping raw
 * detections are merged and their scores added, so a real face, which is
 * found at many nearby positions and sizes, scores far higher than a
 * chance match.
 */
export function detectFaces(image: GrayImage, classify: Classifier): Detection[] {
  const { pixels, width, height } = image;
  const smallest = Math.max(24, Math.round(Math.min(width, height) * 0.12));
  const largest = Math.min(width, height);
  const raw: Detection[] = [];
  for (let size = smallest; size <= largest; size *= 1.1) {
    const step = Math.max(0.1 * size, 1) | 0;
    const offset = (size / 2 + 1) | 0;
    for (let r = offset; r <= height - offset; r += step) {
      for (let c = offset; c <= width - offset; c += step) {
        const q = classify(r, c, size, pixels, width);
        if (q > 0) raw.push({ row: r, col: c, size, score: q });
      }
    }
  }

  raw.sort((a, b) => b.score - a.score);
  const used = new Array<boolean>(raw.length).fill(false);
  const merged: Detection[] = [];
  for (let i = 0; i < raw.length; i++) {
    if (used[i]) continue;
    let row = 0, col = 0, size = 0, score = 0, n = 0;
    for (let j = i; j < raw.length; j++) {
      if (used[j] || overlap(raw[i], raw[j]) <= 0.2) continue;
      used[j] = true;
      row += raw[j].row; col += raw[j].col; size += raw[j].size; score += raw[j].score; n++;
    }
    merged.push({ row: row / n, col: col / n, size: size / n, score });
  }
  return merged.sort((a, b) => b.score - a.score);
}

/** Brightness from RGBA bytes, shrunk by a whole factor so the width is at most `maxWidth`. */
export function toGray(rgba: Uint8Array, width: number, height: number, maxWidth = 400): GrayImage {
  const factor = Math.max(1, Math.ceil(width / maxWidth));
  const w = Math.floor(width / factor);
  const h = Math.floor(height / factor);
  const pixels = new Uint8Array(w * h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let sum = 0;
      for (let dy = 0; dy < factor; dy++) {
        for (let dx = 0; dx < factor; dx++) {
          const i = ((y * factor + dy) * width + x * factor + dx) * 4;
          sum += 2 * rgba[i] + 7 * rgba[i + 1] + rgba[i + 2];
        }
      }
      pixels[y * w + x] = sum / (10 * factor * factor);
    }
  }
  return { pixels, width: w, height: h };
}

/** The image with its width multiplied by `factor` (rows are kept). */
export function scaleWidth(image: GrayImage, factor: number): GrayImage {
  const width = Math.max(1, Math.round(image.width * factor));
  const pixels = new Uint8Array(width * image.height);
  for (let x = 0; x < width; x++) {
    const from = Math.min(image.width - 1, (x + 0.5) / factor - 0.5);
    const x0 = Math.max(0, Math.floor(from));
    const x1 = Math.min(image.width - 1, x0 + 1);
    const t = Math.max(0, from - x0);
    for (let y = 0; y < image.height; y++) {
      const row = y * image.width;
      pixels[y * width + x] = image.pixels[row + x0] * (1 - t) + image.pixels[row + x1] * t;
    }
  }
  return { pixels, width, height: image.height };
}
