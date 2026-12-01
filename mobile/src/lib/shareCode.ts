import { Platform, Share } from 'react-native';

// Opens the phone's share sheet. Where there is none (some browsers), copies the text instead.
// Returns what happened so the screen can say so.
export async function shareOrCopy(text: string): Promise<'shared' | 'copied' | 'failed'> {
  try {
    await Share.share({ message: text });
    return 'shared';
  } catch {
    if (Platform.OS === 'web' && typeof navigator !== 'undefined' && navigator.clipboard) {
      try {
        await navigator.clipboard.writeText(text);
        return 'copied';
      } catch {
        return 'failed';
      }
    }
    return 'failed';
  }
}
