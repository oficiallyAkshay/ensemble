import { short, totals, NO_DATA } from './format.mjs';

// The numbers are a static public file on the footfall branch of the Footfall repository; the site holds no key.
// Nothing about the visitor is sent: no cookies, no referrer, no credentials.
const FILE = 'https://raw.githubusercontent.com/oficiallyAkshay/footfall/footfall/products/ensemble.json';

const els = [...document.querySelectorAll('[data-n]')];
const paint = (t) => {
  for (const el of els) {
    const v = t[el.dataset.n];
    el.textContent = short(v);
    el.classList.toggle('nodata', v === null || v === undefined);
  }
};
paint({});
try {
  const r = await fetch(FILE, { credentials: 'omit', referrerPolicy: 'no-referrer', priority: 'low' });
  if (r.ok) paint(totals(await r.json()));
} catch { /* the file is not there yet or the network is down: the numbers stay at "not enough data yet" */ }
