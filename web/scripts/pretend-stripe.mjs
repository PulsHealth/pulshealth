// A stand-in for Stripe, for the integration tests and scripts/business-demo.sh:
// the calls lib/business/billing.ts and stripe-setup.mjs make, with plain pages
// in place of Stripe's own, and signed events. It keeps everything in memory
// and knows no card. Nothing real is ever sent to it.

import { createHmac, randomBytes } from "node:crypto";
import http from "node:http";

const id = (kind) => `${kind}_${randomBytes(9).toString("hex")}`;
const seconds = () => Math.floor(Date.now() / 1000);
const MONTH = 30 * 86_400;

/** `a[b][0]=c` as an object. */
function decode(form) {
  const root = {};
  for (const [name, value] of new URLSearchParams(form)) {
    const path = name.split(/[[\]]+/).filter(Boolean);
    let at = root;
    path.forEach((key, i) => (at = at[key] ??= i === path.length - 1 ? value : {}));
  }
  return root;
}
const page = (title, body) => `<!doctype html><meta name="viewport" content="width=device-width"><title>${title}</title><style>body{font:17px system-ui;max-width:480px;margin:60px auto;padding:0 20px}button{font:inherit;padding:10px 16px;margin:6px 8px 6px 0}small{color:#666}</style><small>Pretend Stripe. Nothing is charged.</small><h1>${title}</h1><form method="post">${body}</form>`;
const button = (action, label) => `<button name="do" value="${action}">${label}</button>`;

export class PretendStripe {
  /** @type {any[]} */ prices = [];
  /** @type {any[]} */ subscriptions = [];
  /** @type {any[]} */ configurations = [];
  /** @type {any[]} */ hooks = [];
  /** @type {any[]} */ calls = [];
  customers = new Map();
  products = new Map();
  checkouts = new Map();
  portals = new Map();
  /** @type {any} */ server;
  /** `webhook` gets each event's body and signature. */
  constructor({ url = "", webhook, secret }) {
    this.url = url;
    this.webhook = webhook;
    this.secret = secret;
  }

  listen(port) {
    this.server = http.createServer((q, r) => {
      let body = "";
      q.on("data", (d) => (body += d)).on("end", async () => {
        const url = new URL(q.url, this.url);
        const params = decode(q.method === "POST" ? body : url.search);
        try {
          if (!url.pathname.startsWith("/v1/")) return await this.visit(q.method, url, params, r);
          if (!/^Bearer sk_test_/.test(q.headers.authorization ?? "")) return this.json(r, 401, { error: { type: "invalid_request_error" } });
          this.calls.push({ method: q.method, path: url.pathname, params });
          const found = this.answer(q.method, url.pathname.split("/").slice(2), params);
          this.json(r, found ? 200 : 404, found ?? { error: { code: "resource_missing" } });
        } catch (e) {
          this.json(r, 400, { error: { code: e.message } });
        }
      });
    });
    return new Promise((done) => this.server.listen(port, "0.0.0.0", () => done(this)));
  }
  json(r, status, body) {
    r.writeHead(status, { "Content-Type": "application/json", "request-id": "req_pretend" }).end(JSON.stringify(body));
  }

  answer(method, [kind, one, two], p) {
    const post = method === "POST";
    const list = (data) => ({ object: "list", data, has_more: false });
    switch (`${kind}${one === "sessions" || one === "configurations" ? `/${one}` : ""}`) {
      case "customers": {
        const c = { id: id("cus"), ...p };
        this.customers.set(c.id, c);
        return c;
      }
      case "products":
        if (post) this.products.set(one ?? p.id, { ...this.products.get(one), ...p, id: one ?? p.id });
        return this.products.get(one ?? p.id);
      case "prices": {
        if (!post) return list(this.prices.filter((x) => Object.values(p.lookup_keys ?? {}).includes(x.lookup_key)));
        for (const x of this.prices) if (x.lookup_key === p.lookup_key) x.lookup_key = null;
        const x = { ...p, id: id("price"), unit_amount: Number(p.unit_amount), recurring: { ...p.recurring, interval_count: 1 } };
        this.prices.push(x);
        return x;
      }
      case "subscriptions": {
        if (method === "GET") return list(this.subscriptions.filter((s) => s.customer === p.customer));
        const s = this.subscriptions.find((x) => x.id === one);
        if (s) this.end(s, "cancellation_requested");
        return s;
      }
      case "checkout/sessions": {
        if (!post) return list([...this.checkouts.values()].filter((c) => c.customer === p.customer && c.status === "open"));
        if (two) {
          const c = this.checkouts.get(two);
          if (c.status !== "open") throw new Error("checkout_not_open");
          return Object.assign(c, { status: "expired" });
        }
        const c = { ...p, id: id("cs_test"), status: "open" };
        c.url = `${this.url}/checkout/${c.id}`;
        this.checkouts.set(c.id, c);
        return c;
      }
      case "billing_portal/configurations": {
        if (!post) return list(this.configurations);
        const c = this.configurations.find((x) => x.id === two) ?? { id: id("bpc") };
        if (!two) this.configurations.push(c);
        return Object.assign(c, p);
      }
      case "billing_portal/sessions": {
        const c = { ...p, id: id("bps") };
        c.url = `${this.url}/portal/${c.id}`;
        this.portals.set(c.id, c);
        return c;
      }
      case "webhook_endpoints": {
        if (!post) return list(this.hooks);
        const h = this.hooks.find((x) => x.id === one) ?? { id: id("we"), secret: this.secret };
        if (!one) this.hooks.push(h);
        return Object.assign(h, p);
      }
      default:
        return null;
    }
  }

  // ── what a person does on Stripe's pages, and what time does ──────────────

  async event(type, object) {
    const body = JSON.stringify({ id: id("evt"), object: "event", type, livemode: false, data: { object } });
    const t = seconds();
    const v1 = createHmac("sha256", this.secret).update(`${t}.${body}`).digest("hex");
    return this.webhook?.(body, `t=${t},v1=${v1},v0=${"0".repeat(64)}`);
  }
  async pay(checkoutId) {
    const c = this.checkouts.get(checkoutId);
    if (c?.status !== "open") throw new Error("checkout_not_open");
    c.status = "complete";
    const price = this.prices.find((x) => x.id === c.line_items[0].price);
    const s = {
      id: id("sub"), object: "subscription", customer: c.customer, status: "active", created: seconds(), cancel_at: null, cancel_at_period_end: false, canceled_at: null, ended_at: null,
      cancellation_details: { reason: null }, metadata: c.subscription_data?.metadata ?? {},
      items: { data: [{ price, quantity: 1, current_period_end: seconds() + (price.recurring.interval === "year" ? 365 * 86_400 : MONTH) }] },
    };
    this.subscriptions.push(s);
    await this.event("customer.subscription.created", s);
    await this.event("checkout.session.completed", c);
    return c.success_url;
  }
  /** With no event, as if it got lost. */
  end(s, reason) {
    Object.assign(s, { status: "canceled", canceled_at: seconds(), ended_at: seconds(), cancellation_details: { reason } });
  }
  async change(s, what, event = "customer.subscription.updated") {
    Object.assign(s, what);
    return this.event(event, s);
  }
  running(customer) {
    return this.subscriptions.findLast((s) => s.customer === customer && s.status !== "canceled");
  }

  async visit(method, url, params, r) {
    const [, kind, one] = url.pathname.split("/");
    const send = (html) => r.writeHead(200, { "Content-Type": "text/html; charset=utf-8" }).end(html);
    const go = (to) => r.writeHead(303, { Location: to }).end();
    const c = (kind === "checkout" ? this.checkouts : this.portals).get(one);
    if (!c) return r.writeHead(404).end("Not found");
    if (kind === "checkout") {
      const price = this.prices.find((x) => x.id === c.line_items[0].price);
      if (method === "POST") return go(params.do === "pay" ? await this.pay(one) : c.cancel_url);
      return send(page(`${this.products.get(price.product).name}, $${price.unit_amount / 100} a ${price.recurring.interval}`, button("pay", "Pay") + button("back", "Back")));
    }
    const s = this.running(c.customer);
    if (method === "POST" && s) {
      if (params.do === "cancel") await this.change(s, { cancel_at: s.items.data[0].current_period_end });
      else if (params.do === "keep") await this.change(s, { cancel_at: null });
      else if (params.do === "card") await this.change(s, { status: "active" });
      else if (params.do === "fail") await this.change(s, { status: "past_due" });
      else if (params.do !== "back") await this.change(s, { items: { data: [{ ...s.items.data[0], price: this.prices.find((x) => x.id === params.do) }] } });
      return go(c.return_url);
    }
    const now = s?.items.data[0].price;
    return send(page("Your PulsHealth plan", !s ? "No plan is running." : [
      `<p>${this.products.get(now.product).name}, $${now.unit_amount / 100} a ${now.recurring.interval}. ${s.status}</p>`,
      ...this.prices.filter((x) => x.lookup_key && x.id !== now.id).map((x) => button(x.id, `Change to ${this.products.get(x.product).name}, $${x.unit_amount / 100} a ${x.recurring.interval}`)),
      "<hr>", s.cancel_at ? button("keep", "Do not cancel") : button("cancel", "Cancel at the end of the period"), button("card", "Update card"), button("fail", "Pretend a payment failed"), button("back", "Back"),
    ].join("")));
  }
}
