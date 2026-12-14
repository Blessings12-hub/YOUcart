import { formatKwacha } from './money';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// EXPO_PUBLIC_WEB_URL is the address of the deployed web version, for example
// https://youcart.example. Without it, shares carry text only. A link is never
// invented: it is only built when the web address was actually configured.
export function webBase(raw: string | undefined | null): string | null {
  const value = (raw ?? '').trim();
  if (!/^https?:\/\/[^\s/]+/i.test(value)) return null;
  return value.replace(/\/+$/, '');
}

// The address shares point at. Uses EXPO_PUBLIC_WEB_URL when set; on the website it is the site the person is on;
// otherwise the live site, so a shared message always carries a link that opens.
export const DEFAULT_WEB_URL = 'https://youcart-mobile.vercel.app';
export function siteBase(raw: string | undefined | null, origin?: string | null): string {
  return webBase(raw) ?? webBase(origin) ?? DEFAULT_WEB_URL;
}

export function listingLink(base: string | null, listingId: string): string | null {
  return base && UUID.test(listingId) ? `${base}/listing/${listingId.toLowerCase()}` : null;
}

export function sellerLink(base: string | null, sellerId: string): string | null {
  return base && UUID.test(sellerId) ? `${base}/seller/${sellerId.toLowerCase()}` : null;
}

export function listingShareMessage(input: { title: string; price: number; link: string | null }): string {
  const head = `${input.title} for ${formatKwacha(input.price)} on YOUcart`;
  return input.link ? `${head}\n${input.link}` : head;
}

export function sellerShareMessage(input: { name: string; link: string | null }): string {
  const head = `${input.name} on YOUcart`;
  return input.link ? `${head}\n${input.link}` : head;
}

// Opens WhatsApp with the message already written, so the person only chooses who to send it to. It carries only the
// text given; no phone number is added or looked up.
export function whatsappShareUrl(message: string): string {
  return `https://wa.me/?text=${encodeURIComponent(message)}`;
}
