// Bonnetjes en facturen uitlezen met Claude. Alleen voor de ingelogde beheerder.
// Vereist de omgevingsvariabele ANTHROPIC_API_KEY in Vercel.
import Anthropic from '@anthropic-ai/sdk';

const SUPABASE_URL = 'https://cxytwywgsggoagqcypns.supabase.co';
const SUPABASE_KEY = process.env.SUPABASE_PUBLISHABLE_KEY || 'sb_publishable_--lVt_y2Z3GJ5el5DeLyNw_YWqOeR0W';

const SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['leesbaar', 'totaal', 'valuta', 'datum', 'leverancier', 'grootboek', 'omschrijving', 'eur_bedrag', 'zekerheid', 'opmerking'],
  properties: {
    leesbaar: { type: 'boolean', description: 'false als dit geen bon/factuur is of het totaal niet te lezen is' },
    totaal: { type: ['number', 'null'], description: 'Het uiteindelijk betaalde totaalbedrag inclusief btw, fooi en toeslagen, in de valuta van de bon' },
    valuta: { type: ['string', 'null'], description: 'ISO 4217-code van het totaal, bijv. EUR, NZD, AUD, USD, GBP' },
    datum: { type: ['string', 'null'], description: 'Datum van aankoop/factuur als YYYY-MM-DD' },
    leverancier: { type: ['string', 'null'], description: 'Naam van de winkel, het bedrijf of de luchtvaartmaatschappij, kort en netjes' },
    grootboek: { type: 'string', description: 'Code van de best passende kostensoort uit de lijst' },
    omschrijving: { type: 'string', description: 'Korte Nederlandse omschrijving, max 6 woorden, bijv. "Vlucht Auckland - Sydney"' },
    eur_bedrag: { type: ['number', 'null'], description: 'Alleen als op de bon/afschrift expliciet staat wat er in EUR is afgeschreven; anders null' },
    zekerheid: { type: 'string', enum: ['hoog', 'middel', 'laag'] },
    opmerking: { type: ['string', 'null'], description: 'Korte Nederlandse waarschuwing als iets onzeker is, anders null' },
  },
};

async function isAdmin(token) {
  if (!token) return false;
  const h = { apikey: SUPABASE_KEY, Authorization: `Bearer ${token}` };
  const u = await fetch(`${SUPABASE_URL}/auth/v1/user`, { headers: h });
  if (!u.ok) return false;
  const user = await u.json();
  if (!user?.id) return false;
  const p = await fetch(`${SUPABASE_URL}/rest/v1/profiles?select=is_admin&id=eq.${encodeURIComponent(user.id)}`, { headers: h });
  if (!p.ok) return false;
  const rows = await p.json();
  return rows?.[0]?.is_admin === true;
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ error: 'method' });
  const token = (req.headers.authorization || '').replace(/^Bearer\s+/i, '');
  try {
    if (!(await isAdmin(token))) return res.status(403).json({ error: 'forbidden' });
  } catch (e) {
    return res.status(403).json({ error: 'forbidden' });
  }
  if (!process.env.ANTHROPIC_API_KEY) return res.status(503).json({ error: 'not_configured' });

  const { data, media_type, rekeningen, hint } = req.body || {};
  const okType = ['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'application/pdf'].includes(media_type);
  if (!data || typeof data !== 'string' || !okType) return res.status(400).json({ error: 'bad_input' });
  if (data.length > 4_000_000) return res.status(413).json({ error: 'too_large' });

  const lijst = Array.isArray(rekeningen) ? rekeningen.slice(0, 80).map((r) => `${String(r.code).slice(0, 6)} ${String(r.naam).slice(0, 60)}`).join('\n') : '';
  const file = media_type === 'application/pdf'
    ? { type: 'document', source: { type: 'base64', media_type, data } }
    : { type: 'image', source: { type: 'base64', media_type, data } };

  const prompt = `Lees deze bon of factuur uit voor de boekhouding van een Nederlandse tenniscoach die zelf ook internationale toernooien speelt en veel reist.

Regels:
- totaal = het bedrag dat echt betaald is (eindtotaal incl. btw, fooi, servicekosten). Niet het subtotaal, niet de btw, niet het wisselgeld of het "ontvangen contant" bedrag.
- valuta: bepaal de echte valuta. Een "$" is in Nieuw-Zeeland NZD, in Australië AUD, in de VS USD; let op adres, telefoonnummer (+64, +61, +1), btw-term (GST = NZ/AU), plaatsnamen en websites (.co.nz, .com.au).
- datum: de aankoop- of factuurdatum. Let op dag/maand-volgorde: in NZ/AU/EU is het dag/maand, in de VS maand/dag.
- eur_bedrag: alleen invullen als er expliciet staat welk bedrag in euro is afgeschreven (bijv. bij betaling met een buitenlandse kaart).
- grootboek: kies de best passende code uit deze lijst:
${lijst}
- Supermarkt = boodschappen, restaurant/café/afhaal = eten & drinken onderweg, Airbnb/appartement apart van hotels, benzine/diesel/laden = brandstof, snaren/bespannen = bespanning.
${hint ? `\nContext: ${String(hint).slice(0, 300)}` : ''}
Wees eerlijk over onzekerheid via zekerheid en opmerking.`;

  try {
    const client = new Anthropic();
    const response = await client.beta.messages.create({
      model: 'claude-opus-5-6',
      max_tokens: 4000,
      betas: ['server-side-fallback-2026-07-01'],
      fallbacks: 'default',
      output_config: { effort: 'medium', format: { type: 'json_schema', schema: SCHEMA } },
      messages: [{ role: 'user', content: [file, { type: 'text', text: prompt }] }],
    });
    if (response.stop_reason !== 'end_turn') return res.status(502).json({ error: 'no_output', reason: response.stop_reason });
    const text = response.content.filter((b) => b.type === 'text').map((b) => b.text).join('');
    return res.status(200).json(JSON.parse(text));
  } catch (error) {
    if (error instanceof Anthropic.AuthenticationError) return res.status(503).json({ error: 'bad_key' });
    if (error instanceof Anthropic.RateLimitError) return res.status(429).json({ error: 'rate_limited' });
    if (error instanceof Anthropic.APIError) return res.status(502).json({ error: 'api', status: error.status });
    return res.status(500).json({ error: 'failed' });
  }
}
