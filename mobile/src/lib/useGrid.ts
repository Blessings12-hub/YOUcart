import { useWindowDimensions } from 'react-native';

import { gridFor } from '../domain/grid';

export function useGrid() {
  const { width } = useWindowDimensions();
  return gridFor(width);
}
