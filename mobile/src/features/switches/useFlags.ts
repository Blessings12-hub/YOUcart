import { useEffect, useState } from 'react';

import { ALL_OFF, type FeatureFlags } from '../../domain/switches';
import { fetchFlags } from './api';

let cache: { at: number; flags: FeatureFlags } | null = null;

// The switches, read once and kept for a minute. Until the answer arrives (or if it fails) everything counts as OFF.
export function useFlags(): FeatureFlags {
  const [flags, setFlags] = useState<FeatureFlags>(cache?.flags ?? ALL_OFF);
  useEffect(() => {
    let alive = true;
    if (cache && Date.now() - cache.at < 60_000) return;
    void fetchFlags().then((f) => {
      cache = { at: Date.now(), flags: f };
      if (alive) setFlags(f);
    });
    return () => { alive = false; };
  }, []);
  return flags;
}
