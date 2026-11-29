import { Image, StyleSheet, Text, View } from 'react-native';

import { colors } from '../theme';

const mark = require('../../assets/brand/logo-mark.png');

type Props = { size?: number; showName?: boolean; stacked?: boolean };

// The YOUcart logo: the black Y-and-cart mark, with the name beside or under it. "YOU" is dark and "cart" is orange.
export function Logo({ size = 40, showName = true, stacked = false }: Props) {
  return (
    <View style={[styles.row, stacked ? styles.stacked : null]} accessible accessibilityRole="image" accessibilityLabel="YOUcart">
      <Image source={mark} style={{ width: size, height: size, borderRadius: size * 0.22 }} />
      {showName ? (
        <Text style={[styles.name, { fontSize: size * (stacked ? 0.7 : 0.6) }]}>
          <Text style={{ color: colors.ink }}>YOU</Text>
          <Text style={{ color: colors.accent }}>cart</Text>
        </Text>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: 'row', alignItems: 'center', gap: 10 },
  stacked: { flexDirection: 'column', gap: 8 },
  name: { fontWeight: '800', letterSpacing: -0.5 },
});
