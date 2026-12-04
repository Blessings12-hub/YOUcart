// Photos are never cropped: they are only shrunk, keeping their shape. The longest side (width OR height) is capped,
// so a tall phone photo is limited as well as a wide one.
export const PHOTO_MAX_EDGE = 1600;

export function photoResizeFor(width: number, height: number, max: number = PHOTO_MAX_EDGE): { width: number } | { height: number } | null {
  if (!(width > 0) || !(height > 0)) return null;
  if (Math.max(width, height) <= max) return null;
  return width >= height ? { width: max } : { height: max };
}

// A small copy (longest side 480) is stored next to each new photo, so lists and cards download a few KB instead of the full photo.
// Older photos have no small copy; the app then falls back to the full photo.
export const THUMB_MAX_EDGE = 480;
export function thumbPathFor(path: string): string {
  return /\.jpg$/i.test(path) ? path.replace(/\.jpg$/i, '_t.jpg') : path;
}
