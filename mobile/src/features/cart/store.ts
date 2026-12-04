import AsyncStorage from '@react-native-async-storage/async-storage';
import { useEffect, useState } from 'react';

import { addToCart, parseCart, removeFromCart, setCartQuantity, type CartItem } from '../../domain/cart';
import { supabase } from '../../lib/supabase';
import { onUserChange } from '../../lib/userScope';

// Each signed-in person has their own cart. It is saved on the server (so it survives signing out, a new phone or a new
// web address) and a copy is kept on the phone under that person's own name (so it opens without a connection).
// It stays until the person requests the item or removes it. A visitor's cart lives on the phone only; when the visitor
// signs in, those items are added to their own cart.
const GUEST_KEY = 'youcart.cart.v2.guest';
const OLD_SHARED_KEY = 'zedmarket.cart.v1'; // the old single slot shared by every account on the phone
const keyFor = (userId: string | null) => (userId ? `youcart.cart.v2.${userId}` : GUEST_KEY);

let items: CartItem[] = [];
let owner: string | null = null;
let generation = 0; // changes whenever the person changes, so a slow answer for the previous person is thrown away
const listeners = new Set<(c: CartItem[]) => void>();

function publish() {
  listeners.forEach((l) => l(items));
}

async function saveLocal(userId: string | null, list: CartItem[]) {
  try { await AsyncStorage.setItem(keyFor(userId), JSON.stringify(list)); } catch { /* the cart still works for this session */ }
}

async function pushToServer(userId: string | null, list: CartItem[]) {
  if (!userId) return;
  const { error } = await supabase.rpc('cart_set', { p_items: list });
  if (error) console.warn('[cart] could not save the cart to the server', error.message);
}

async function pullFromServer(): Promise<CartItem[] | null> {
  const { data, error } = await supabase.rpc('cart_get');
  if (error) { console.warn('[cart] could not read the cart from the server', error.message); return null; }
  return parseCart(JSON.stringify(data ?? []));
}

// Called when the signed-in person changes (including signing out).
export async function bindCartUser(userId: string | null) {
  const gen = ++generation;
  owner = userId;
  items = [];
  publish();
  let local: CartItem[] = [];
  try { local = parseCart(await AsyncStorage.getItem(keyFor(userId))); } catch { /* start empty */ }
  if (gen !== generation) return;
  items = local;
  publish();
  if (!userId) return;

  // Anything added while signed out joins the person's own cart, then the visitor copy is cleared.
  let guest: CartItem[] = [];
  try { guest = parseCart(await AsyncStorage.getItem(GUEST_KEY)); } catch { /* none */ }
  const server = await pullFromServer();
  if (gen !== generation) return;
  let merged = server ?? local;
  for (const g of guest) merged = addToCart(merged, g);
  if (server === null) merged = local.length > 0 ? merged : guest; // offline: keep what the phone has
  items = merged;
  publish();
  await saveLocal(userId, merged);
  if (guest.length > 0) {
    try { await AsyncStorage.removeItem(GUEST_KEY); } catch { /* fine */ }
  }
  // The old shared slot is not trusted any more: it may belong to another account.
  try { await AsyncStorage.removeItem(OLD_SHARED_KEY); } catch { /* fine */ }
  if (server === null || guest.length > 0 || JSON.stringify(server) !== JSON.stringify(merged)) await pushToServer(userId, merged);
}

onUserChange((userId) => { void bindCartUser(userId); });

async function commit(next: CartItem[]) {
  const who = owner;
  const gen = generation;
  items = next;
  publish();
  await saveLocal(who, next);
  if (gen === generation) await pushToServer(who, next);
}

export async function addItem(item: CartItem) { await commit(addToCart(items, item)); }
export async function setQuantity(listingId: string, quantity: number) { await commit(setCartQuantity(items, listingId, quantity)); }
export async function removeItem(listingId: string) { await commit(removeFromCart(items, listingId)); }

export function useCart(): CartItem[] {
  const [state, setState] = useState<CartItem[]>(items);
  useEffect(() => {
    listeners.add(setState);
    setState(items);
    return () => { listeners.delete(setState); };
  }, []);
  return state;
}
