export function deliveryTotals(subtotal: number, fulfillment: 'dine_in' | 'delivery', feeMinor = 0) {
  const fee = fulfillment === 'delivery' && Number.isSafeInteger(feeMinor) && feeMinor >= 0 && feeMinor <= 1000000 ? feeMinor : 0;
  return { subtotal, fee, total: subtotal + fee };
}
