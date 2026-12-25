// The two apps that connect a phone to an account. Each opens a page of its own,
// and gets the same pairing link back.

export type Phone = "iphone" | "android";

export const PHONES: Record<Phone, { name: string; page: string; route: string }> = {
  iphone: { name: "iPhone", page: "/connect/iphone", route: "/api/auth/connect-iphone" },
  android: { name: "Android phone", page: "/connect/android", route: "/api/auth/connect-android" },
};
