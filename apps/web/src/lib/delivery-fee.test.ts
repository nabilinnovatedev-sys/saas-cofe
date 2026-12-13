import { describe, expect, it } from 'vitest';
import { deliveryTotals } from './delivery-fee';
describe('delivery totals disclosed before checkout', () => {
  it('adds 15 MAD once to the order subtotal, including multiple products', () => {
    expect(deliveryTotals(8000, 'delivery', 1500)).toEqual({ subtotal: 8000, fee: 1500, total: 9500 });
  });
  it('never charges delivery for dine-in', () => {
    expect(deliveryTotals(8000, 'dine_in', 1500)).toEqual({ subtotal: 8000, fee: 0, total: 8000 });
  });
  it('supports free delivery and older menu responses', () => {
    expect(deliveryTotals(1000, 'delivery').total).toBe(1000);
    expect(deliveryTotals(1000, 'delivery', 0).fee).toBe(0);
  });
  it.each([-100, 1.5, NaN, Infinity, 1000001])('does not display an invalid fee %s', value => {
    expect(deliveryTotals(1000, 'delivery', value).fee).toBe(0);
  });
});
