import { useEffect, useRef, useState } from 'react';
import { Image, type ImageProps } from 'react-native';

// An image that tries again by itself when the network drops while it loads (common on mobile data).
// It retries up to three times with a growing pause, adding a small query value so the phone does not reuse the failed answer.
export function RetryImage({ source, onError, fallbackUri, ...rest }: ImageProps & { fallbackUri?: string }) {
  const [attempt, setAttempt] = useState(0);
  const [useFallback, setUseFallback] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  useEffect(() => () => { if (timer.current) clearTimeout(timer.current); }, []);

  let src = useFallback && fallbackUri ? { uri: fallbackUri } : source;
  if (attempt > 0 && src && typeof src === 'object' && !Array.isArray(src) && 'uri' in src && src.uri) {
    const sep = src.uri.includes('?') ? '&' : '?';
    src = { ...src, uri: `${src.uri}${sep}r=${attempt}` };
  }

  return (
    <Image
      {...rest}
      source={src}
      onError={(e) => {
        // No small copy (an older listing): use the full photo straight away.
        if (fallbackUri && !useFallback) { setUseFallback(true); setAttempt(0); return; }
        if (attempt < 3) {
          timer.current = setTimeout(() => setAttempt((a) => a + 1), 1000 * 2 ** attempt);
        }
        onError?.(e);
      }}
    />
  );
}
