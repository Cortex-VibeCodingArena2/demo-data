// Vérifie la cohérence de l'entreprise fictive : personas uniques, références valides, boîtes mail rattachées.
import { readdirSync, readFileSync } from 'node:fs';

const root = new URL('../', import.meta.url);
const read = (path) => JSON.parse(readFileSync(new URL(path, root), 'utf8'));
const errors = [];
const check = (ok, message) => { if (!ok) errors.push(message); };

const company = read('company.json');
const personas = read('personas.json');
const ids = new Set(personas.map((p) => p.id));
check(ids.size === personas.length, 'personas.json : identifiants en double');
for (const p of personas) {
  for (const key of ['id', 'first_name', 'name', 'email', 'role', 'service']) check(typeof p[key] === 'string' && p[key], `persona ${p.id} : champ ${key} manquant`);
  check(p.email.endsWith(`@${company.domain}`), `persona ${p.id} : e-mail hors du domaine ${company.domain}`);
}
const ref = (where, id) => check(ids.has(id), `${where} : persona inconnu « ${id} »`);
const roles = new Set(personas.map((p) => p.role));

for (const source of ['gmail', 'drive', 'calendar']) {
  const items = read(`story/${source}.json`);
  check(new Set(items.map((i) => i.id)).size === items.length, `story/${source}.json : identifiants en double`);
  for (const item of items) {
    const where = `story/${source}.json#${item.id}`;
    check(Number.isInteger(item.days_ago), `${where} : days_ago doit être un entier`);
    check(typeof item.title === 'string' && item.title, `${where} : titre manquant`);
    for (const role of item.read_roles ?? []) check(roles.has(role), `${where} : rôle inconnu « ${role} »`);
    if (source === 'gmail') { ref(where, item.from); item.to.forEach((id) => ref(where, id)); }
    if (source === 'drive') { ref(where, item.owner); item.shared_with.forEach((id) => ref(where, id)); }
    if (source === 'calendar') { ref(where, item.organizer); item.attendees.forEach((id) => ref(where, id)); }
  }
}

for (const file of readdirSync(new URL('mailboxes/', root))) {
  const persona = file.replace(/\.json$/, '');
  ref(`mailboxes/${file}`, persona);
  const items = read(`mailboxes/${file}`);
  check(Array.isArray(items) && items.length > 0, `mailboxes/${file} : boîte vide`);
  check(new Set(items.map((i) => i.id)).size === items.length, `mailboxes/${file} : identifiants en double`);
  for (const item of items) check(['gmail', 'drive', 'calendar'].includes(item.source), `mailboxes/${file}#${item.id} : source inconnue`);
}

if (errors.length) { console.error(errors.join('\n')); process.exit(1); }
console.log(`OK : ${personas.length} personas, histoire commune et ${readdirSync(new URL('mailboxes/', root)).length} boîtes mail cohérentes.`);
