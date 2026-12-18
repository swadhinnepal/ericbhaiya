# Generator catalog schema (Heme)

The app bundles `GenSpot/Resources/GeneratorCatalog.json`:

```json
{
  "version": 1,
  "checked": "2026-12-17",
  "models": [
    {
      "id": "honda-eu2200i",              // lowercase brand-model, unique
      "brand": "Honda",
      "model": "EU2200i",
      "aliases": ["EU2200ITAN"],          // other names people search for (SKU, "Companion"), may be []
      "runningWatts": 1800,               // rated / running watts, on GASOLINE for dual/tri fuel
      "startingWatts": 2200,              // peak / starting watts, null if not stated
      "fuel": "Gasoline",                 // "Gasoline", "Dual fuel (gasoline/propane)", "Tri fuel", "Propane"
      "inverter": true,                   // true for inverter generators, false for open-frame/conventional
      "coFeature": "shutoff",             // "none" | "shutoff" | "ul2201" | "unknown"
      "coFeatureName": "CO-MINDER",       // the maker's name for its CO feature, null if none
      "ul2201Source": null,               // REQUIRED https URL when coFeature == "ul2201", else null
      "source": "https://...",            // https page that states the running watts (maker page preferred)
      "sourceName": "Honda Power Equipment product page",
      "sourceQuote": "Rated AC output 1800 W",   // short exact text from the source (<= 15 words)
      "notes": null                       // anything odd (discontinued, model-year differences)
    }
  ]
}
```

Rules
- Only include a model when a real page states its running watts. Never guess a number.
- `coFeature: "ul2201"` only with a source that says the model is certified/listed to UL 2201
  (the CO emission-rate standard). A CO shutoff / CO sensor (PGMA G300, CO-SENSE, CO-MINDER,
  CO Shield, CO Guard, CO Protect, CO Alert...) is `"shutoff"`, NOT ul2201: it turns the engine off,
  it does not lower the CO the engine makes.
- Unknown CO feature: `"unknown"`, not `"none"`.
- Size class in the app comes from runningWatts: under 4,000 small; 4,000-7,500 medium; over 7,500 large.
- `runningWatts` must be the HIGHEST running rating (gasoline for dual/tri fuel). Propane / natural-gas
  watts go in `notes` only. A dual-fuel unit is the same engine on every fuel, so it is never sized down.
- `fuel` must be exactly one of "Gasoline", "Dual fuel (gasoline/propane)", "Tri fuel", "Propane";
  `inverter` true or false (the app shows "Inverter" / "Regular"). Both are shown and searched, but
  never change the CO rate: no primary measurement shows propane, natural gas or an inverter reliably
  lowers CO per hour (see `fuel_inverter.md`). The tests check all of this.
