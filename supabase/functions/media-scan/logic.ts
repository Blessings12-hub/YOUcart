// File checks for the Media Library scan. This is not antivirus: it catches disguised files and active PDF content.
// Bytes to text one byte per character. Done in small pieces: spreading up to a million bytes into
// String.fromCharCode in one go throws "Maximum call stack size exceeded", which made every PDF fail to scan.
export const ascii = (b: Uint8Array, from: number, to: number) => {
  let out = '';
  for (let i = from; i < to; i += 8192) out += String.fromCharCode(...b.subarray(i, Math.min(i + 8192, to)));
  return out;
};

// Returns 'clean' or a short reason the file is refused.
export function verdict(mime: string, head: Uint8Array): 'clean' | string {
  switch (mime) {
    case 'image/jpeg':
      return head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff ? 'clean' : 'not a real JPEG';
    case 'image/png':
      return ascii(head, 1, 4) === 'PNG' && head[0] === 0x89 ? 'clean' : 'not a real PNG';
    case 'image/webp':
      return ascii(head, 0, 4) === 'RIFF' && ascii(head, 8, 12) === 'WEBP' ? 'clean' : 'not a real WebP';
    case 'video/mp4':
    case 'video/quicktime':
      return ['ftyp', 'moov', 'mdat', 'free', 'wide'].includes(ascii(head, 4, 8)) ? 'clean' : 'not a real video';
    case 'application/pdf': {
      if (ascii(head, 0, 5) !== '%PDF-') return 'not a real PDF';
      const text = ascii(head, 0, head.length);
      return /\/(JavaScript|JS|Launch|OpenAction|EmbeddedFile)\b/.test(text) ? 'PDF contains scripts or embedded files' : 'clean';
    }
    default:
      return 'unsupported type';
  }
}

