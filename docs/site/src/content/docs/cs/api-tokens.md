---
title: API tokeny pro skripty
description: Umožněte skriptu nebo jiné aplikaci volat API Inventaria s osobním tokenem, který můžete omezit a zrušit.
sourceHash: "882a6237483fc0d251813f84507be87fd56132ed"
---

Osobní API token umožňuje skriptu volat API vaším jménem bez hesla,
přihlašovacího kroku nebo opakovaného obnovování tokenu. Vytvoříte ho v části
**Předvolby → Soukromí a zabezpečení → API tokeny**; formulář popisuje stránka
[Nastavení a účet](../settings-and-account/#api-tokens). Token se zobrazí jen
jednou a začíná na `inv_pat_`, takže uniklý token se dá snadno vyhledat.

![Stránka API tokenů ukazuje tokeny Jen čtení, Čtení a zápis a Pouze doručování dokumentů. Každá karta ukazuje přístup, skupinu, vypršení platnosti a možnost zrušení.](../../../assets/screenshots/api-tokens.png)

Posílejte ho v hlavičce `Authorization` každého požadavku:

```sh
curl -H "Authorization: Bearer $INVENTARIO_TOKEN" \
  https://inventario.example.com/api/v1/groups
```

- **Žádný CSRF token ani cookie.** Zápisy fungují jen s touto hlavičkou,
  protože se nepoužívá nic, co prohlížeč posílá sám od sebe. Pošlete právě
  jednu hlavičku `Authorization`: požadavek se dvěma je odmítnut.
- Tokeny **Jen čtení** smějí používat `GET`, `HEAD` a `OPTIONS`. Tokeny
  **Čtení a zápis** smějí používat všechny metody, ale rozhoduje i vaše role ve
  skupině: token pozorovatele nemůže nic změnit, ať má jakýkoli přístup.
- **Token omezený na jednu skupinu** dostane u jakékoli jiné skupiny odpověď
  403 `api_token.group_not_allowed`. S přístupem **Jen čtení** nebo **Čtení a zápis** vrátí `GET /api/v1/groups` tuto skupinu.
- **Pouze doručování dokumentů** (`intake`) může volat `POST /api/v1/g/{groupSlug}/intake` pro jednu vybranou skupinu. Vaše role v ní musí umožňovat přidávání položek. Identifikátor skupiny uvidíte v adrese v prohlížeči za `/g/`.
  Opuštěním skupiny zrušíte vlastní tokeny omezené na tuto skupinu. Další požadavky s těmito tokeny vrátí 401 `api_token.invalid`.
- **Limity počtu požadavků** platí zvlášť pro každou adresu a pro každý token.
  Výchozí limit je 1000 požadavků za hodinu pro každý z nich; provozovatel ho
  nastavuje pomocí `INVENTARIO_RUN_GLOBAL_RATE_LIMIT` a
  `INVENTARIO_RUN_GLOBAL_RATE_WINDOW`. Po překročení limitu přijde odpověď 429
  s hlavičkou `Retry-After`.

## Které endpointy používat ve skriptech {#which-endpoints-to-script-against}

API patří samotné aplikaci a není stabilním rozhraním pro integrace: mění se
spolu s aplikací. Zůstaňte proto u verze Inventaria, pro kterou byl skript
napsán, a před aktualizací si přečtěte
[seznam změn](https://github.com/denisvmedia/inventario/blob/master/CHANGELOG.md).
Všechny endpointy uvádí stránka [Reference API](../api/). Token je určen pro
tyto části API; u nich je také změna nejméně pravděpodobná:

- `GET /api/v1/groups` pro zjištění slugu každé skupiny, ke které má token
  přístup, a `GET /api/v1/groups/{groupID}`, `…/members`,
  `…/members/{userID}/avatar` a `…/collection-set` pro podrobnosti o jedné
  skupině, její členy, jejich fotky a její
  [sadu Sbírka](../groups-and-sharing/#add-the-collection-set). Nic jiného pod
  `/api/v1/groups` token nepřijímá, a to ani pro čtení.
- Data skupiny pod `/api/v1/g/{groupSlug}/`: `locations`, `areas`,
  `commodities` (položky), `files`, `tags`, `loans`, `services`, `maintenance`,
  `search` a `exports` a k tomu `uploads` pro přidávání souborů.
- `POST /api/v1/g/{groupSlug}/intake`, který z dokumentu z jiného systému
  vytvoří koncept ve Schránce a přijímá pouze token. Viz
  [Dokumenty z jiných systémů](../documents-from-other-systems/).
- Stahování souborů: odpověď pro soubor obsahuje podepsané URL s krátkou
  platností. Ty stahujte bez hlavičky `Authorization`.

Například takto vypíšete položky ve skupině se slugem `home-x7k2`:

```sh
curl -H "Authorization: Bearer $INVENTARIO_TOKEN" \
  https://inventario.example.com/api/v1/g/home-x7k2/commodities
```

Token nelze použít pro nic, co se týká samotného účtu, ani když je platný;
takový požadavek skončí chybou 403 `api_token.endpoint_not_allowed`. Jde
o přihlášení, odhlášení a
`/auth/me`, nastavení dvoufaktorového ověření, `/users/me` (profil, relace a
endpointy tokenů, takže token nemůže vytvořit další token), vytváření a
opouštění skupin a jejich správu, pozvánky do skupiny (včetně jejich výpisu,
protože odkaz s pozvánkou umožní svému držiteli do skupiny vstoupit), přijímání
pozvánek, oblast správy a back office. To dělejte v prohlížeči.

## Chyby {#errors}

| Stav | Kód | Význam |
| --- | --- | --- |
| 401 | `api_token.invalid` | Token je neznámý, má chybný formát, byl zrušen nebo vypršel, případně je účet jeho vlastníka neaktivní. Odpověď neuvádí, o který případ jde. |
| 401 | `api_token.ambiguous_credentials` | Požadavek obsahoval více než jednu hlavičku `Authorization`. |
| 403 | `api_token.read_only` | Token jen pro čtení se pokusil něco změnit. |
| 403 | `api_token.scope_not_allowed` | Endpoint podporující tokeny odmítl token pro doručování, protože požadavek nesměřoval na doručovací endpoint. |
| 403 | `api_token.group_not_allowed` | Token je omezen na jinou skupinu. |
| 403 | `api_token.endpoint_not_allowed` | Tento endpoint tokeny nepřijímá. |
| 422 | `api_token.group_required` | Při vytváření tokenu pro doručování vyberte skupinu. |
| 429 | `api_token.rate_limited` | Příliš mnoho požadavků. Počkejte tolik sekund, kolik uvádí `Retry-After`. |

Každé použití tokenu se zapisuje do auditního protokolu serveru (nejvýše jednou za
pět minut pro každý token), stejně jako jeho vytvoření a zrušení.
