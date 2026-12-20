---
title: Dokumenty z jiných systémů
description: Posílejte dokumenty do Schránky Inventaria nebo je připojte přímo k položce podle jejího inventárního čísla.
sourceHash: "15f8ea41dbbd151861124c617df5add9dabd5335"

---

Jiný systém, ve kterém máte dokumenty, například
[Paperless-ngx](https://docs.paperless-ngx.com/), může do Inventaria posílat
každou fakturu nebo účtenku. Z dokumentu bez inventárního čísla se může ve
[Schránce](../inbox/) skupiny stane [koncept nové položky](../items/#drafts-of-a-new-item)
s připojeným dokumentem a s údaji, které druhý systém už zná. Koncept pak
dokončíte jako kterýkoli jiný. Skupiny mohou před vytvořením konceptů
[naskenovat doručené přílohy](#scan-delivered-documents).

Druhý systém volá jeden endpoint s [osobním API tokenem](../api-tokens/).
Inventario druhý systém nikdy nevolá zpět: neotevírá adresu dokumentu a druhý
systém pro něj vůbec nemusí být dosažitelný.

## Co koncept obsahuje {#what-the-draft-holds}

| Odeslané pole | Stane se |
| --- | --- |
| `title` | Názvem konceptu. |
| `source_url` | Prvním z **Odkazů** konceptu. |
| `seller` | Prodejcem konceptu: nastaví se, pokud už skupina prodejce s tímto názvem má, jinak se nabídne v kroku **Nákup** konceptu, kde ho můžete vytvořit. |
| `purchase_date` | Datem nákupu. |
| `amount`, `currency` | Původní cenou a její měnou. |
| `warranty_expires_at` | Datem konce záruky. |
| `serial_number` | Sériovým číslem. |
| `notes` | Polem **Poznámky** v konceptu. |
| `document_type` | Štítkem druhu přílohy. Kategorie souboru se určuje podle typu MIME. |
| `file` | Samotným dokumentem, připojeným ke konceptu jako soubor skupiny. |

Při doručení přímo do konceptu se vyplní jen pole, která odesílatel poskytne.
Zbytek můžete doplnit při dokončování položky.

Řádek konceptu ve Schránce uvádí, odkud koncept pochází, například
**Z Paperless-ngx**, a pokud byla odeslána adresa dokumentu, odkazuje na
dokument v tomto systému. Položka, kterou z konceptu vytvoříte, si odkaz
ponechá jako **Zdroj** na kartě **Podrobnosti**.

Přímé doručení do konceptu najdete v části **Schránka → Koncepty**.
V části **Přidáno ze souborů** se zobrazují nahrané soubory a skenované dokumenty.

Pokud zásilka obsahuje `source_url`, po dokončení konceptu se dokument zobrazí
také na kartě **Soubory → Odkazy na dokumenty**. Když ze skenu vznikne více
položek, mají všechny stejný odkaz. Vložte stejnou adresu u další položky
a pomocí **Také u položek** přejděte na ostatní.
Viz [Odkaz na externí dokument](../files-and-photos/#link-an-external-document).

![Karta Koncepty ve Schránce s konceptem označeným Z Paperless-ngx](../../../assets/screenshots/inbox-drafts.png)

![Položka vytvořená z doručeného konceptu, se zdrojem Paperless-ngx na kartě Podrobnosti](../../../assets/screenshots/item-source.png)

## Připojení k existující položce {#attach-to-an-existing-item}

Pošlete v poli `asset_id` inventární číslo položky, například `A-0042`.
Soubor se zobrazí na kartě **Soubory** se štítkem podle pole
`document_type`. Adresa z pole `source_url` se zobrazí v části
**Odkazy na dokumenty**. Můžete poslat soubor, odkaz nebo obojí.
Údaje položky zůstanou stejné a ve Schránce nevznikne koncept ani sken.

Inventární číslo vyplňte před prvním doručením. Opakované odeslání s jiným
číslem dokument nepřesune. Pokud jste zvolili špatnou položku, připojte
soubor nebo odkaz ke správné položce a odeberte ho z té původní.
Viz [Soubory a fotografie](../files-and-photos/).

## Nastavení {#set-it-up}

1. V Inventariu otevřete **Nastavení skupiny → Dokumenty z jiných systémů**
   ve skupině, do které mají dokumenty chodit. Klikněte na **Vytvořit token
   pro doručování** a potvrďte své přihlašovací údaje. Token doručuje do této skupiny.
2. Zkopírujte celou hodnotu **Authorization**, dokud je zobrazená. Token se
   ukáže jen jednou. Zkopírujte adresu webhooku a podle zobrazených přepínačů
   a parametrů [nastavte webhook v Paperless-ngx](#configure-the-webhook).
3. Po prvním doručení obnovte **Aktivitu tokenů pro doručování** a zkontrolujte
   čas posledního použití. Výsledný koncept otevřete ve **Schránce**.

![Nastavení skupiny s vytvořením tokenu, postupem pro Paperless-ngx a aktivitou tokenů](../../../assets/screenshots/group-document-delivery-setup.png)

Pro ruční nastavení nebo jiného odesílatele:

1. V Inventariu vytvořte token v části **Předvolby → Soukromí a zabezpečení →
   API tokeny** (viz [Nastavení a účet](../settings-and-account/#api-tokens)).
   Vyberte přístup **Pouze doručování dokumentů** a omezte ho na skupinu, do které
   dokumenty patří. Účet, kterému token patří, potřebuje v této skupině roli,
   která smí přidávat položky, tedy ne **Pozorovatel**.
2. Zjistěte identifikátor skupiny v prohlížeči. Je to část za `/g/`
   v adrese libovolné stránky skupiny.
3. Nasměrujte druhý systém na
   `https://inventario.example.com/api/v1/g/<group slug>/intake` s hlavičkou
   `Authorization: Bearer <token>` a posílejte pole popsaná níže.

## Paperless-ngx {#paperless-ngx}

Tento postup vyžaduje [Paperless-ngx 3.6.2](https://github.com/paperless-ngx/paperless-ngx/releases/tag/v3.6.2) nebo novější.
Požadavek odesílá Paperless-ngx. Server v domácí síti tak může doručovat
dokumenty na veřejnou adresu HTTPS hostovaného Inventaria. Inventario uloží
doručená pole a případnou přílohu.

### Kdy a kam dokumenty posílat {#choose-when-and-where-to-send}

1. V části **Workflows** vytvořte jeden pracovní postup pro každou skupinu
   Inventaria. Cílovou skupinu určuje její identifikátor v adrese webhooku.
2. Použijte spouštěč **Manual**. Po kontrole dokumentu a doplnění hodnot
   zvolte **Actions → Run workflow** v dokumentu nebo vyberte více
   dokumentů a spusťte postup ze seznamu.
3. Oddělte skupiny pomocí filtrů spouštěče. Například dokumenty pro
   skupinu Domov označte štítkem `inventario-home` a vyberte ho pod
   **Any Tags**. Lze filtrovat také podle typu dokumentu, korespondenta,
   cesty úložiště nebo dotazu na vlastní pole.
4. Při spuštění nechte filtry aktivní. U jednotlivého dokumentu zrušte
   volbu, která je ignoruje. V seznamu se filtry uplatní ve výchozím stavu.

Spouštěč **Document Added** odešle dokument při jeho přijetí. Pomocí
**Document Updated** můžete aktualizovat nedotčený koncept, když opravíte údaje
v Paperless-ngx. Které změny Inventario použije, najdete v části
[Opětovné odeslání dokumentu](#sending-a-document-again). **Consumption Started**
filtruje podle názvu souboru, cesty nebo pravidla pošty ještě před načtením
metadat.

### Nastavení webhooku {#configure-the-webhook}

- Do **Webhook url** zadejte
  `https://inventario.example.com/api/v1/g/<group slug>/intake`.
- Zapněte **Use parameters for webhook body**.
- Pro odeslání původního souboru zapněte **Include document** a vypněte
  **Send webhook payload as JSON**.
- V části **Webhook headers** přidejte `Authorization` s hodnotou
  `Bearer inv_pat_…` a použijte token omezený na tuto skupinu.

Uživatelé s oprávněním spravovat pracovní postupy mají k postupům sdílený
přístup. Vidí hlavičky webhooků včetně tokenů. Pro každý postup vytvořte
samostatný token a po jeho odstranění token zrušte. Viz
[oprávnění k pracovním postupům](https://docs.paperless-ngx.com/usage/#workflow-permissions).

Přidejte **Webhook params** v uvedeném pořadí. Když Paperless-ngx nedokáže
hodnotu doplnit, může vynechat příslušné pole i všechna následující.

| Název | Hodnota |
| --- | --- |
| `title` | `{{doc_title}}` |
| `document_id` | `{{doc_id}}` |
| `source_system` | `paperless-ngx` |
| `source_instance` | Stálý název této instalace Paperless, například `home` |
| `source_name` | `Paperless-ngx` |
| `source_url` | `{{doc_url}}` |
| `seller` | `{{correspondent}}` |
| `purchase_date` | `{{created}}` |

Chcete-li používat stejný postup i pro existující položky, vytvořte
v Paperless-ngx textové vlastní pole **Inventario asset ID**.
Za `purchase_date` přidejte parametr webhooku `asset_id` s hodnotou
`{{ custom_fields | get_cf_value("Inventario asset ID", "") }}`.
Před spuštěním postupu vyplňte inventární číslo u dokumentu.
Pokud pole zůstane prázdné, dokument se doručí do Schránky.

Hodnotu `source_instance` neměňte. Jiná hodnota dá každému dokumentu
v Inventariu novou identitu. Pokud už pracovní postup posílá dokumenty
bez tohoto pole, ponechte ho vynechané a zachováte jejich identity.

Do `PAPERLESS_URL` zadejte adresu, na které uživatelé otevírají Paperless-ngx.
Pokud nastavení chybí, vynechte parametr `source_url`. Když Inventario běží
v místní síti, ponechte výchozí hodnotu
`PAPERLESS_WEBHOOKS_ALLOW_INTERNAL_REQUESTS=true`. Pokud nastavíte
`PAPERLESS_WEBHOOKS_ALLOWED_PORTS`, přidejte port Inventaria.

Chcete-li poslat cenu z peněžního vlastního pole **Price**, přidejte
`amount` s hodnotou `{{ custom_fields | get_cf_value("Price", "") }}`.
Hodnota se doručí společně s měnou, například `EUR12.30`.

Další parametry přidejte za povinná pole. Použijte vlastní názvy polí
a typů dokumentů z Paperless-ngx.

- Pro `warranty_expires_at` použijte datumové pole, například
  **Warranty until**, s hodnotou
  `{{ custom_fields | get_cf_value("Warranty until", "") }}`.
- Pro `document_type` přiřaďte názvům typů podporované druhy, například
  `{% if document_type == "Invoice" %}invoice{% elif document_type == "Warranty" %}warranty{% elif document_type == "Manual" %}manual{% endif %}`.
- Pro `serial_number` použijte textové pole **Serial number** a hodnotu
  `{{ custom_fields | get_cf_value("Serial number", "") }}`.
- Pro `notes` použijte dlouhé textové pole **Inventario notes** a hodnotu
  `{{ custom_fields | get_cf_value("Inventario notes", "") }}`.
  Vestavěné poznámky dokumentu nemají v Paperless-ngx vlastní zástupnou hodnotu.

Paperless-ngx 3.6.2 zachová identifikátor jako `A-0042`. Při ověření dlouhého
textu nahradil lomítka a dvojtečky pomlčkami, odstranil nové řádky a ponechal
prvních 255 znaků. Použijte krátkou poznámku nebo ji dopište v Inventariu.
Přidání těchto polí může při dalším odeslání aktualizovat nedotčený koncept.
Viz [Opětovné odeslání dokumentu](#sending-a-document-again).

### Kopie souboru nebo odkaz {#keep-a-copy-or-deliver-a-link}

Při zapnutém **Include document** obsahuje koncept kopii původního souboru.
Kopie se započítá do úložiště skupiny a zůstane dostupná i po odstranění
dokumentu z Paperless-ngx. Podporovaný formát otevřete v náhledu souboru.

Pokud stačí odkaz, vypněte **Include document** a ponechte `source_url`.
V tomto režimu můžete zapnout **Send webhook payload as JSON**. Koncept
ukáže odkaz bez náhledu a miniatury. K otevření odkazu potřebují členové
přístup k dokumentu v Paperless-ngx.

Pokud chcete adresu přidat k existující položce nebo ji použít u více položek,
viz [Odkaz na externí dokument](../files-and-photos/#link-an-external-document).

Na dokončené položce můžete odkaz v části **Odkazy na dokumenty**
přejmenovat nebo odebrat. Opětovné doručení ponechá váš název
a dříve odebrané odkazy neobnoví.

Po exportu a importu do nové databáze Paperless-ngx může nový dokument
dostat číslo dokumentu trvale smazaného před exportem. Pokud obnovený server
používá stejnou adresu, zkontrolujte odkazy na dokumenty smazané před exportem.
Starý odkaz může otevřít jiný dokument.

### Vypršení časového limitu a velké dávky {#handle-timeouts-and-large-batches}

Paperless-ngx čeká nejvýše pět sekund na každý krok, například na připojení,
odeslání části požadavku nebo odpověď. Použijte konečnou adresu Inventaria,
protože webhook nesleduje přesměrování. Po chybové odpovědi může Paperless-ngx
požadavek zopakovat až třikrát. Vypršení časového limitu a chyby připojení
pouze zapíše do protokolu.

Jakmile Inventario přijme celý požadavek a uloží případnou přílohu, má na
dokončení doručení až dvě minuty, i když Paperless-ngx už na odpověď nečeká.
Při přerušení nahrávání koncept nevznikne. Při vypršení limitu zkontrolujte
Schránku. Pokud koncept stále chybí, pošlete dokument znovu. Stejná pole a
soubor druhý koncept nevytvoří. Viz
[Opětovné odeslání dokumentu](#sending-a-document-again).

Ruční spuštění pošle jeden požadavek na dokument. Výchozí limit je
1 000 požadavků na token za hodinu. Větší výběr rozdělte na menší dávky
a před další dávkou počkejte na obnovu kvóty. Při překročení limitu
Inventario vrátí HTTP 429. Viz [API tokeny](../api-tokens/).

## Pole {#fields}

Endpoint přijímá pole jako formulář (`application/x-www-form-urlencoded`),
jako vícedílný formulář (`multipart/form-data`) s dokumentem v části
pojmenované `file`, nebo jako plochý objekt JSON bez dokumentu. Pole odeslané
dvakrát se odmítne, stejně jako neznámé pole, takže se překlep ukáže v logu
druhého systému a nezahodí se potichu. V JSON je pole řetězec; `document_id`,
`source_system` a `source_instance` mohou být i celá čísla, která se čtou
jako jejich číslice.

| Pole | Povinné | Formát |
| --- | --- | --- |
| `title` | ano | Nejvýše 255 znaků. |
| `source_system` | ano | Identifikátor systému: písmena, číslice, tečky, pomlčky a podtržítka, začíná písmenem nebo číslicí, nejvýše 255 bajtů, například `paperless-ngx`. Na velikosti písmen nezáleží. |
| `document_id` | ano | Identifikátor dokumentu v tomto systému, nejvýše 255 bajtů. |
| `source_instance` | ne | Rozliší dvě instalace jednoho systému, například `home` a `office`, nejvýše 255 bajtů. Pokud máte jen jednu, vynechte ho. |
| `source_name` | ne | Jak se systém zobrazí, například `Paperless-ngx`, nejvýše 100 znaků. Bez něj Schránka ukazuje `source_system`. |
| `source_url` | ne | Adresa dokumentu v tomto systému: absolutní adresa `http` nebo `https` bez uživatelského jména a hesla, nejvýše 2048 znaků. Uloží se a zobrazuje se, Inventario ji nikdy neotevírá. |
| `seller` | ne | Nejvýše 100 znaků. |
| `purchase_date` | ne | `YYYY-MM-DD` nebo datum a čas ve formátu RFC 3339, ze kterého se zachová datum. |
| `asset_id` | ne | Inventární číslo existující položky ve skupině tokenu, například `A-0042`. Přijímá i text `a-42`, `A42`, `#42` nebo `42`. |
| `amount` | ne | Číslo nula nebo větší, s nejvýše 13 číslicemi před desetinnou tečkou a nejvýše dvěma za ní, například `129.90`, volitelně za kódem měny (`EUR129.90`). |
| `currency` | ne | Třípísmenný kód, například `EUR`. Pokud `amount` začíná kódem, musí se oba shodovat. |
| `warranty_expires_at` | ne | Datum ve formátu `YYYY-MM-DD` nebo RFC 3339. Uloží se pouze datum. |
| `serial_number` | ne | Sériové číslo položky jako text. |
| `notes` | ne | Až 1 000 kódových jednotek UTF-16 podle počítání v editoru položky. |
| `document_type` | ne | `invoice`, `receipt`, `manual`, `warranty`, `photo` nebo `other`. Na velikosti písmen nezáleží. Účtenka dostane štítek faktury. Volba `other` nepřidá štítek. Štítek se použije pouze u přílohy. |
| `file` | ne | Dokument, jen ve vícedílném formuláři. Jakýkoli typ souboru, který aplikace přijímá při nahrávání, až do limitu nahrávání na serveru. |

Každé pole je text bez znaků NUL. Písmena, číslice a znaky běžného ASCII
zaberou jeden bajt na znak; písmeno s diakritikou zabere dva bajty nebo víc.
Pole kromě souboru mohou mít dohromady 64 KiB. Volání curl, které posílá
dokument, vypadá takto:

```sh
curl -H "Authorization: Bearer $INVENTARIO_TOKEN" \
  -F title="Invoice 2024-117" -F source_system=paperless-ngx \
  -F document_id=117 -F source_url=https://paperless.example.com/documents/117/ \
  -F amount=EUR129.90 -F file=@invoice-117.pdf \
  https://inventario.example.com/api/v1/g/home-x7k2/intake
```

## Skenování doručených dokumentů {#scan-delivered-documents}

Správci skupiny mohou v [Nastavení skupiny → AI](../groups-and-sharing/#choose-the-groups-ai-scanning)
zapnout **Skenovat dokumenty z jiných systémů**. Skupina musí mít dostupného
poskytovatele AI. Podporované přílohy se objeví ve Schránce v části
**Přidáno ze souborů** s označením odesílatele. V dávce můžete zkontrolovat
nalezené produkty a vytvořit koncept pro každý, který chcete ponechat.
Odpověď je 201 se stavem `batch`. Koncepty vzniknou až po kontrole.

U všech produktů mají přednost doručený prodejce, datum nákupu a měna.
Při jediném produktu se použije i doručená částka, sériové číslo a datum
konce záruky. Cena naskenovaná v jiné měně zůstane prázdná, pokud odesílatel
neposlal cenu pro daný produkt.
Název produktu ze skenu má přednost před názvem dokumentu.
Dávku lze naskenovat znovu, dokud nevznikly koncepty. Změny dokumentu,
který už je ve frontě, se ignorují s důvodem `scanned`.

Běžný koncept vznikne, pokud je skenování vypnuto, příloha chybí nebo
má nepodporovaný formát, poskytovatel je nedostupný nebo je fronta plná.

## Opětovné odeslání dokumentu {#sending-a-document-again}

`source_system`, `source_instance` a `document_id` určují dokument ve
skupině. Při opakovaném odeslání se použije stejné doručení. Odpověď obsahuje
hodnotu `delivery`:

| Doručení | Stav HTTP | Co Inventario provedlo |
| --- | --- | --- |
| `created` | 201 | Přijalo první doručení. Přímé připojení vrátí `state: "item"` a `commodity_id` položky. |
| `unchanged` | 200 | Rozpoznalo stejná pole a stejný soubor. Opakování může dokončit rozpracované doručení. |
| `updated` | 200 | Zapsalo nové údaje do nedotčeného konceptu nebo s nimi dokončilo rozpracované doručení. |
| `ignored` | 200 | Ponechalo předchozí doručení. Důvod uvádí `ignored_reason`. |

Aktualizovat lze otevřený koncept, jehož revize, odkazy na přílohy a údaje
o souboru odpovídají poslednímu doručení. Pole vynechaná v novém doručení se
vymažou. Jiný soubor nahradí doručenou přílohu. Původní soubor přejde do
koše, pokud na něj nic dalšího neodkazuje. Doručení bez souboru ponechá
současnou přílohu. Pokud se stejný soubor pošle s opraveným typem dokumentu,
Inventario na příloze změní štítek. Pokud soubor používají i jiné záznamy,
ponechají si původní přílohu a koncept dostane opravenou kopii.

Pokud má někdo při aktualizaci koncept otevřený, dialog při dalším uložení
upozorní na zastaralou revizi. Koncept z obnovené zálohy bez uložené revize
doručení se považuje za upravený.

Hodnota `ignored_reason` je `draft_edited` po změně konceptu nebo souboru,
`item` po dokončení konceptu jako položky, `removed` po odstranění konceptu
nebo položky a `scanned` po zařazení dávky ke skenování. Opakování ignorovaného doručení znovu vrátí `ignored`. Pro nový
koncept téhož dokumentu použijte jiný `source_instance`.

Změna dokumentu doručeného přímo k položce se ignoruje s důvodem `item`.
Přidání `asset_id` k dřívějšímu doručení vrátí `target_changed`, pokud
je koncept ještě otevřený.

`state` v odpovědi říká, co se s dokumentem stalo: `pending`, dokud doručení
nevytvořilo koncept, `batch` pro dávku zařazenou ke skenování, `draft`, dokud jeho koncept čeká ve Schránce, `item`,
jakmile se z konceptu stala položka, a `removed`, když byl koncept zahozen
nebo položka smazána. Stav `removed` má i dokument, jehož dávka byla ze
Schránky smazána dřív, než vznikl jeho koncept; opětovné odeslání ho nevrátí.

[Úplná záloha skupiny](../backup-and-restore/#what-a-backup-includes)
obsahuje to, co si Inventario pamatuje o přijatých dokumentech, takže ani
dokument odeslaný znovu po obnovení druhý koncept nevytvoří. Co s tím dělá
každá strategie obnovení, popisuje oddíl
[Dokumenty z jiných systémů](../backup-and-restore/#documents-from-other-systems)
na stránce Zálohování a obnovení.

## Chyby {#errors}

| Stav | Kód | Význam |
| --- | --- | --- |
| 401 | `api_token.invalid` | Token je neznámý, poškozený, zrušený nebo prošlý, nebo je účet jeho vlastníka neaktivní. |
| 403 | `intake.api_token_required` | Požadavek přišel z relace prohlížeče. Endpoint přijímá jen API token. |
| 403 | `api_token.read_only` | Token smí jen číst. |
| 403 | `api_token.group_not_allowed` | Token je omezen na jinou skupinu. |
| 403 | | Účet tokenu má ve skupině roli **Pozorovatel**. |
| 409 | `intake.document_conflict` | Dokument je v dávce ve Schránce nebo v konceptu, ale skupina nemá záznam o doručení, které je vytvořilo. Odmítnuté doručení nic neuloží, ani soubor, který neslo. Smažte tuto dávku a zahoďte tento koncept a pak dokument pošlete znovu, nebo ho pošlete s jiným `source_instance`. |
| 413 | | Dokument nebo pole jsou větší, než je povoleno. |
| 415 | | Tělo není formulář, vícedílný formulář ani JSON. |
| 422 | | Pole chybí, je neznámé, odeslané dvakrát nebo ve špatném formátu; odpověď ho uvádí. |
| 422 | `intake.asset_not_found` | Inventární číslo neodpovídá dostupné položce ve skupině. Položky v Koši nejsou k dispozici. |
| 422 | `intake.nothing_to_attach` | Při doručení k položce chybí soubor i adresa `source_url`. |
| 423 | | Ve skupině probíhá migrace měny. Pošlete dokument znovu později. |
| 429 | | Příliš mnoho požadavků nebo příliš mnoho nahrávání najednou. |
