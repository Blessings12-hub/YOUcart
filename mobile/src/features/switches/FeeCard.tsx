import { useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { formatKwacha } from '../../domain/money';
import { toBuyerQuote, toSellerQuote, type BuyerQuote, type SellerQuote } from '../../domain/switches';
import { supabase } from '../../lib/supabase';
import { colors, radius, spacing } from '../../theme';

// A plain price breakdown. Renders nothing while commission and service fees are switched off.
export function FeeCard({ orderId, role }: { orderId: string; role: 'buyer' | 'seller' }) {
  const [buyer, setBuyer] = useState<BuyerQuote | null>(null);
  const [seller, setSeller] = useState<SellerQuote | null>(null);

  useEffect(() => {
    let alive = true;
    void supabase.rpc('order_fee_quote', { p_order: orderId }).then(({ data, error }) => {
      if (!alive || error) return;
      if (role === 'buyer') setBuyer(toBuyerQuote(data));
      else setSeller(toSellerQuote(data));
    });
    return () => { alive = false; };
  }, [orderId, role]);

  if (buyer?.active) {
    return (
      <View style={styles.card}>
        <Text style={styles.title}>What you pay</Text>
        <Text style={styles.line}>Item: {formatKwacha(buyer.item)}</Text>
        {buyer.delivery > 0 ? <Text style={styles.line}>Delivery: {formatKwacha(buyer.delivery)}</Text> : null}
        <Text style={styles.line}>YOUcart service fee: {formatKwacha(buyer.serviceFee)}</Text>
        <Text style={styles.total}>Total: {formatKwacha(buyer.total)}</Text>
        {!buyer.agreed ? <Text style={styles.small}>The service fee is fixed when the seller confirms the order.</Text> : null}
      </View>
    );
  }
  if (seller?.active) {
    return (
      <View style={styles.card}>
        <Text style={styles.title}>What you earn</Text>
        <Text style={styles.line}>Item: {formatKwacha(seller.item)}</Text>
        <Text style={styles.line}>YOUcart commission ({seller.commissionPct}%): {formatKwacha(seller.commission)}</Text>
        <Text style={styles.total}>You keep: {formatKwacha(seller.youKeep)}</Text>
        {!seller.agreed ? <Text style={styles.small}>The commission is fixed when you confirm the order.</Text> : null}
      </View>
    );
  }
  return null;
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.xs },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  line: { fontSize: 14, color: colors.text },
  total: { fontSize: 15, fontWeight: '700', color: colors.text },
  small: { fontSize: 12, color: colors.muted },
});
