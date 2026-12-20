---
title: Položky
description: Přidávání, úpravy a uspořádání věcí, které vlastníte — pole, přidávání ze souborů, koncepty, stav, ceny, stránka s detailem a hromadné akce.
sourceHash: "2b6bae4445a3520e49a0f0f7018e0d412dfbf2d0"
---

**Položka** je cokoli, o čem chcete mít přehled: spotřebič, notebook, kus
nábytku, nářadí. Tato stránka popisuje vše o položkách: jejich přidávání
(ručně, pomocí AI nebo mnoha najednou ze souborů), všechna pole formuláře,
stránku s detailem položky a její karty, úpravy položky, životní cyklus stavu,
ceny a měny, titulní fotku a to, jak na stránce **Všechny položky** položky
najít, seřadit a hromadně upravit.

![Stránka Všechny položky s mřížkou položek inventáře a ovládacími prvky hledání a filtrů](../../../assets/screenshots/items-list.png)

**Všechny položky** je výchozí stránka každé skupiny. Počet na ní odpovídá
aktuálním filtrům. Ve výchozím pohledu otevřete odpovídající položky
kliknutím na počet položek bez umístění nebo se zárukou, která brzy vyprší.
Tyto odkazy se objeví, jen když nějaké takové položky existují. Odkaz na
záruky navíc závisí na tom, zda skupina Záruky zobrazuje. Tlačítkem
**Zrušit umístění** vedle vybraného umístění znovu zahrnete všechna umístění
i nezařazené položky a hledání zůstane zachováno.

Na telefonu jsou nad seznamem pole hledání, **Filtry**, **Pohledy** a nabídka
řazení a rozložení, takže první položky uvidíte bez posouvání. Viz
[Na telefonu](#on-a-phone). Stejné ovládací prvky kromě nabídky **Pohledy**
fungují i uvnitř oblasti.

## Přidání položky {#add-an-item}

1. Klikněte na **Přidat položku** v postranním panelu nebo na stránce
   **Všechny položky**.
2. Otevře se dialog **Přidat položku**. Pokud je na vašem serveru zapnuté
   skenování pomocí AI, začíná na obrazovce **Vyplnit pomocí AI**; jinak se
   otevře rovnou formulář.
3. Zvolte, jak začít:
   - **Vyplnit pomocí AI**: přetáhněte fotku nebo PDF s účtenkou či fakturou
     a nechte AI formulář předvyplnit (viz
     [Dialog Přidat položku krok za krokem](#the-add-item-dialog-step-by-step)).
   - **Vyplnit ručně**: údaje zadáte sami.
4. Vyplňte **Základní údaje**. Jednoduché položce stačí název, typ a množství:
   klikněte na **Přidat položku** a položka se hned uloží. Chcete-li nejdřív
   zaznamenat nákup, záruku, doplňky nebo soubory, klikněte místo toho na
   **Pokračovat**; tlačítko **Přidat položku** je na každém kroku. Nová
   položka se otevře, abyste ji mohli zkontrolovat, a kurzor bude v poli
   s jejím názvem.

Jak přidat několik položek najednou z hromádky účtenek nebo fotek, popisuje
oddíl [Přidání položek ze souborů](#add-items-from-files).

:::tip
Chcete-li položku zařadit už při přidávání, otevřete její
[oblast](../locations-and-areas/) a zvolte **Přidat položku** nad polem
hledání oblasti. Položku můžete také přidat ze stránky **Všechny položky**
a umístění jí přiřadit později.
:::

## Dialog Přidat položku krok za krokem {#the-add-item-dialog-step-by-step}

Dialog má pět očíslovaných kroků, které nahoře ukazuje dělený ukazatel
průběhu: **Základní údaje → Nákup → Záruka → Doplňky → Soubory**. Mezi kroky
se pohybujete tlačítky **Pokračovat** a **Zpět**, nebo kliknutím na úsek,
který jste už navštívili, na něj rovnou přeskočíte. Skupina, která skrývá
Záruky, nemá krok **Záruka**, ledaže položka už záruku má, například
obnovený koncept, který ji obsahoval.

Tlačítko **Přidat položku** je na každém kroku a uloží obsah všech kroků
včetně souborů, které jste přidali v kroku **Soubory**. Nejdřív zkontroluje
každý krok: prázdné povinné pole nebo hodnota, kterou je třeba opravit
v kroku, který jste už vyplnili, například datum nákupu v budoucnosti nebo
hodnota vlastního pole, otevře příslušný krok s vyznačeným polem, místo aby
se přeskočila. Stisknutím klávesy Enter v poli přejdete na další krok;
v posledním kroku **Soubory** položku uložíte.

**Pokračovat**, **Zpět** i kliknutí na úsek přesunou fokus na řádek pod
názvem dialogu, který krok pojmenovává, například „Krok 2 z 5 — Nákup“.
Čtečka obrazovky ho přečte a klávesa Tab pokračuje do kroku. Když
**Pokračovat** nebo **Přidat položku** najde pole, které je třeba opravit,
fokus přejde na první takové pole a čtečka obrazovky s ním přečte i jeho
chybu.

Když dialog zavřete tlačítkem **Zrušit**, klávesou Escape nebo tlačítkem
zavření, fokus se vrátí na tlačítko **Přidat položku**, kterým jste dialog
otevřeli: v postranním panelu, na telefonu na stránce **Analýzy** v části
Sestavy a analýzy, nebo přímo na stránce. Pokud jste dialog otevřeli z jeho webové adresy, fokus
přejde na tlačítko **Přidat položku** na stránce **Všechny položky**.

Stejný dialog upravuje existující položku, když ve formuláři úprav položky
kliknete na **Všechna pole** (viz [Úprava položky](#edit-an-item)). Jeho
nadpis pak zní **Upravit položku**, na každý úsek lze kliknout hned od začátku
a tlačítko **Uložit změny** je na každém kroku, takže můžete změnit jedno pole
a uložit ho, aniž byste procházeli ostatní.

![Dialog Přidat položku otevřený v kroku Základní údaje s děleným ukazatelem průběhu nahoře](../../../assets/screenshots/add-item-dialog.png)

### Vyplnění pomocí AI {#fill-with-ai}

Skenování pomocí AI funguje, když má vaše skupina poskytovatele AI: vlastního
poskytovatele skupiny, kterého nastaví správce skupiny (viz
[Volba skenování pomocí AI pro skupinu](../groups-and-sharing/#choose-the-groups-ai-scanning)),
vlastního poskytovatele organizace, kterého nastaví správce v back
office, nebo poskytovatele serveru. Když žádného nemá nebo je skenování pomocí
AI pro skupinu vypnuté, dialog se otevře rovnou na formuláři, pod poli kroku
**Základní údaje** se objeví krátká poznámka, že skenování pomocí AI není
k dispozici, a položku vyplníte sami.

Pokud je skenování pomocí AI k dispozici:

1. Na obrazovce **Vyplnit pomocí AI** přetáhněte soubory, nebo je vyberte
   kliknutím. Podporované formáty: **JPG, PNG, WEBP, HEIC/HEIF nebo PDF, až
   5 souborů**. Nejlépe funguje zřetelná fotka položky i s jejím štítkem,
   případně PDF s účtenkou nebo fakturou.
2. Klikněte na **Naskenovat soubory**. AI soubory přečte a v kroku
   **Zkontrolujte rozpoznané údaje** ukáže každou nalezenou hodnotu
   s ukazatelem míry jistoty.
3. Zrušte zaškrtnutí u všeho, co vypadá špatně, a kliknutím na **Použít tyto hodnoty**
   předvyplňte formulář.
4. Naskenované soubory se k položce připojí automaticky; spravujete je v kroku
   **Soubory**.

Skenování nikdy nenahradí to, co jste zadali, pokud o to nepožádáte. Když pole
už obsahuje vaši hodnotu, kontrola ukáže obě, **Vaše** a **Sken**, a pole
je zpočátku nezaškrtnuté; zaškrtněte ho, chcete-li převzít hodnotu ze skenu. Štítky
fungují stejně, jen se zaškrtnuté naskenované štítky přidají k vašim štítkům,
místo aby je nahradily. To platí i při pozdějším opětovném skenování: hodnota,
kterou vyplnil dřívější sken, se počítá jako vaše. Výchozí měna nové
položky vaší hodnotou není, takže měna ze skenu je zpočátku zaškrtnutá.
Vaší hodnotou není ani krátký název, který formulář vytvoří z názvu, jenž jste
zadali, ani [vlastní pole](../custom-fields/), které pořád obsahuje výchozí
hodnotu danou typem položky. Když položku upravujete, počítají se její
uložené hodnoty jako vaše.

Sken také navrhne štítek a název pro každý naskenovaný soubor a kontrola
uvede, kolik souborů návrh dostalo. V kroku **Soubory** se navržený štítek
zobrazí u souboru jako čip s jiskrou: faktura nebo účtenka dostane štítek
**Faktura**, návod **Návod**, záruční list **Záruka** a fotka produktu
**Fotka**. Pokud je štítek špatně, čip odeberte. Navržený název, například
„Faktura Bosch, březen 2024“, nahradí v poli názvu název souboru a je
označený stejnou jiskrou; přepište ho, chcete-li ho změnit. Co nastavíte sami,
zůstane: soubor, kterému jste dali název, si ho ponechá, soubor, který už
jeden z těchto čtyř štítků má, jiný nedostane, a sken nevrátí štítek, který
jste odebrali, bez ohledu na to, kolik skenů ho navrhlo. Jakmile navržený
název změníte, i zpět na název souboru, další skeny už název nemění. Štítek,
který ručně přidáte zpět, je váš a zobrazí se bez jiskry.

Když dokončujete uložený koncept, soubor, který už koncept obsahuje (v části
**Uloženo s konceptem**), se znovu nepřidá, ať ho naskenujete znovu, nebo ho
vyberete v kroku **Soubory**. Ponechá si název a štítky, se kterými byl
uložen; návrhy ze skenu se na něj nepoužijí, takže je případně změňte na
jeho řádku.

Několik věcí, které je dobré vědět:

- Pokud AI najde víc než jeden produkt, zobrazí výzvu
  **Vyberte, kterou položku přidat** a předvyplní tu, kterou zvolíte. Ostatní
  pak přidejte zvlášť.
- Pokud skenování pomocí AI není zapnuté, uvidíte o tom zprávu;
  pokračujte kliknutím na **Vyplnit ručně**.
- Počet skenování je omezený, takže vás aplikace občas může požádat,
  abyste chvíli počkali.

Více o přílohách najdete na stránce [Soubory a fotky](../files-and-photos/).

## Přidání položek ze souborů {#add-items-from-files}

Pokud je na vašem serveru zapnuté skenování pomocí AI, můžete mu
předat dávku účtenek, faktur a fotek produktů a pro každý produkt, který
chcete ponechat, dostanete [koncept](#drafts-of-a-new-item). Skenování běží na
serveru, takže během něj můžete stránku zavřít nebo pokračovat v jiném
zařízení.

1. Na stránce **Všechny položky** přetáhněte soubory na stránku, nebo klikněte
   na **Přidat ze souborů** a vyberte je. Tlačítko i oblast pro přetažení mají
   k dispozici členové, kteří mohou upravovat položky.
2. Dialog **Přidat položky ze souborů** soubory vypíše. Uvádí, kolik souborů
   dávka pojme, jak velký může každý být a kolik skenů proběhne za hodinu.
   Soubor, který odeslat nelze, zůstane v seznamu s uvedeným důvodem a vynechá
   se: typ, který sken nečte (čte JPEG, PNG, WebP a PDF), příliš velký soubor
   nebo soubor nad limit dávky. Nepřečte ani fotku ve formátu HEIC, který iPhony
   používají ve výchozím nastavení: uložte ji jako JPEG a přidejte ji znovu.
3. Ve výchozím nastavení je každý soubor samostatný nákup. Z účtenky, na které
   je několik produktů, vznikne jeden produkt za každý řádek. Pokud všechny
   soubory ukazují jednu položku (například fotka položky, fotka jejího štítku
   a účtenka), zapněte **Všechny soubory ukazují jednu položku**: naskenují se
   společně a vznikne z nich jeden produkt.
4. Klikněte na **Naskenovat N souborů**. Soubory se nahrají jeden po druhém,
   pak se dávka zařadí do fronty a otevře se stránka s její kontrolou.

### Kontrola dávky {#review-a-batch}

Stránka kontroly uvádí každý nákup s jeho stavem: čeká ve frontě, čeká na
hodinový limit skenů, skenuje se, nalezené produkty, nebo proč soubor nešlo
přečíst. Skeny nad hodinový limit čekají ve frontě a spustí se samy;
nezahazují se.

![Stránka kontroly dávky dvou souborů: tři produkty nalezené na faktuře a jeden na fotce, všechny zaškrtnuté, dole tlačítko Vytvořit 4 koncepty](../../../assets/screenshots/batch-review.png)

U každého produktu stránka ukazuje název, značku a model a částku daného
řádku na účtence, nikdy ne celkovou částku účtenky. Řádek s několika
stejnými kusy (dva hrnky za 24,00) ukazuje **Množství** 2 s částkou celého
řádku.

- Zaškrtněte produkty, které chcete ponechat. Na začátku jsou zaškrtnuté
  všechny.
- Pokud sken přečetl **Množství** špatně, opravte ho.
- Otevřete **N použitých údajů** a uvidíte každou hodnotu, kterou sken
  přečetl, s mírou jistoty a pod názvem každého pole i hodnoty, které přečetl
  pro [vlastní pole](../custom-fields/#custom-fields-read-by-ai) vaší
  skupiny. Hodnota přečtená s jistotou pod 30 % je zpočátku nezaškrtnutá.
  Když zaškrtnutí hodnoty zrušíte, zůstane dané pole v konceptu prázdné. Prázdná zůstane
  i hodnota, kterou sken nepřečetl: neznámá cena není cena 0. Viz
  [Neznámá částka není nula](#unknown-is-not-zero).
- Klikněte na **Vytvořit N konceptů**. Každý zaškrtnutý produkt dostane právě
  jeden koncept a produkty, které jste nezaškrtli, se označí jako
  **Vynecháno**. Pokud není zaškrtnutý žádný, má tlačítko text **Vynechat vše**.
  Volba, kterou jste právě udělali a která se ještě ukládá, dorazí na server
  dřív, takže ji koncepty vždy dostanou.

Každý koncept dostane soubory svého nákupu, takže jedna účtenka je připojená
ke každé položce, která z ní vznikla: tentýž soubor, ne kopie. Prodejce,
kterého sken přečetl a kterého vaše skupina už má, se v konceptu nastaví;
jakýkoli jiný prodejce se nabídne v kroku **Nákup** konceptu, kde ho můžete
vytvořit. Kliknutím na **Pokračovat** vedle produktu otevřete jeho koncept
v dialogu **Přidat položku** a položku dokončíte.

Co zvolíte, se ukládá na serveru, takže kontrola vypadá stejně v každém
zařízení. Opětovné kliknutí na **Vytvořit N konceptů**, třeba po výpadku
spojení nebo v jiném zařízení, nikdy nevytvoří druhý koncept pro produkt,
který už koncept má.

Další akce na stránce kontroly:

- **Zastavit skenování** zastaví soubory, které ještě čekají ve frontě. Už
  vytvořené koncepty zůstanou.
- **Zopakovat nedokončené** vrátí do fronty soubory, které selhaly nebo byly
  zastaveny. Už naskenované soubory se znovu neskenují, takže otevření stránky
  ani opakování nikdy sken nezopakuje.
- **Naskenovat znovu** naskenuje jeden soubor znovu a nahradí jeho produkty.
  Nabízí se, když soubor nečeká ani se neskenuje a žádný z jeho produktů nemá
  koncept, a během vytváření konceptů je neaktivní. Pokud vznikl koncept,
  který stránka ještě neukázala (odpověď na **Vytvořit N konceptů** se
  ztratila), nebo se soubor po kliknutí na **Zastavit skenování** pořád skenuje, stránka
  to oznámí a nic nenaskenuje; pak koncepty ukáže.
- Tlačítko s ikonou koše dávku odstraní. Koncepty z ní vytvořené zůstanou; její
  soubory, které nic jiného nepoužívá, půjdou do [Koše](../trash/).

Dávky jsou uvedené na kartě **Přidáno ze souborů** v horní části stránky
**Všechny položky** se souhrnem, například „2 koncepty vytvořeny, 1 soubor
nečitelný“. **Zkontrolovat** otevře dávku, která na vás čeká, a **Otevřít**
otevře kteroukoli jinou. Tlačítko s ikonou koše odstraní dávku, která se právě
neskenuje.

[Schránka](../inbox/#finish-a-batch-of-files) uvádí každou dávku, která není
dokončená: soubory, které ještě čekají nebo se skenují, produkty, které čekají
na vaše rozhodnutí nebo na svůj koncept, nebo soubor, který nešlo přečíst.

Soubor, který jste přetáhli, je běžný soubor skupiny: najdete ho na stránce
[Soubory](../files-and-photos/), kde je v jeho detailu uvedeno
**Přidáno ze souborů**. Pokud dialog zavřete dřív, než se dávka zařadí do
fronty (například po neúspěšném nahrání), soubory, které už nahrál, půjdou do
[Koše](../trash/).

Sken také pro každý soubor navrhne typ a název a nastaví je na souboru,
jakmile je soubor naskenovaný:

- Z typu se stane štítek: faktura nebo účtenka dostane štítek **Faktura**,
  návod štítek **Návod**, záruční list štítek **Záruka** a fotka produktu
  štítek **Fotka**. Jakýkoli jiný soubor štítek nedostane.
- Název je krátký a čitelný, například „Faktura Bosch, březen 2024“, a je
  v jazyce dokumentu. Název souboru se nemění.

Co nastavíte sami, zůstane. Sken soubor změní jen tehdy, když je soubor
pořád takový, jak ho nahrání nechalo: jeho název je stále název souboru bez
přípony a nemá žádný ze štítků **Faktura**, **Návod**, **Záruka** a **Fotka**.
Soubor, který jste přejmenovali nebo kterému jste dali jeden z těchto štítků
dřív, než sken skončil, si ponechá, co jste mu dali, a nedostane ani jeden
návrh; jakýkoli jiný štítek návrhům nebrání. Návrh, kterým si sken není jistý,
se vynechá. **Naskenovat znovu** soubor nechá být, jakmile ho sken jednou
změnil. Soubor, který [poslal jiný systém](../documents-from-other-systems/),
se neskenuje, takže si ponechá název, se kterým přišel.

Soubor dostane nový název a štítek ve stejném kroku, který ho označí jako
naskenovaný, takže stránka dávky je ukáže, jakmile je soubor naskenovaný, bez
nutnosti stránku znovu načíst. Chcete-li je zkontrolovat nebo změnit, otevřete koncept: jeho
soubory jsou v kroku **Soubory** v části **Uloženo s konceptem**.

## Všechna pole {#all-the-fields}

Formulář je rozdělený do pěti kroků. Povinných je jen několik polí (v aplikaci
jsou označená hvězdičkou).

### Základní údaje {#basics}

| Pole | Poznámky |
| --- | --- |
| **Název** * | Celý název, např. „Myčka nádobí Bosch SMV6ZCX42E“. |
| **Krátký název** * | Označení o 1–40 znacích, které se používá v kompaktních seznamech. U nové položky se při psaní řídí názvem zkráceným na celá slova v délce nejvýše 20 znaků, dokud nezadáte vlastní krátký název. |
| **Značka** | Kdo věc vyrobil, např. „Bosch“. Nejvýše 100 znaků. Při psaní se nabízejí značky, které už vaše skupina používá, nejčastější první; vyberte jednu kliknutím, nebo šipkami a klávesou Enter. |
| **Model** | Název nebo číslo modelu, např. „SMV6ZCX42E“. Nejvýše 100 znaků. Kompaktní karty, řádky seznamu a stránka položky ukazují pod názvem položky „Značka · Model“; položka, která nemá ani jedno, tam ukazuje svůj krátký název. Karty s fotkami ukazují pod názvem „Značka · Model“, pokud položka má aspoň jedno z nich. |
| **Adresy URL produktu** | Odkazy na stránku produktu, podporu nebo dokumentaci. Přidat jich můžete, kolik chcete. |
| **Typ** * | Jeden z [typů položek](../item-types/) vaší skupiny. Nová skupina začíná typy **Spotřebič**, **Elektronika**, **Vybavení**, **Nábytek**, **Oblečení** a **Ostatní**. Chcete-li přidat nový typ, aniž byste opustili formulář, zvolte **Nový typ** na konci seznamu. |
| **Množství** * | Kolik kusů vlastníte (viz [Množství a sady](#quantity-and-bundles)). |
| **Umístění** / **Oblast** | Výběrová pole se zobrazí při úpravě. Položka přidaná ze seznamu oblasti se do ní zařadí automaticky. Kde položka je: nejdřív vyberte umístění, pak oblast. Obojí je nepovinné. Vlastníci a správci mohou ve výběrových polích přidat i nové umístění nebo oblast. Viz [Umístění a oblasti](../locations-and-areas/). |
| **Stav** | Jen při úpravě položky a jen pro zobrazení: měníte ho tlačítkem **Změnit stav** na stránce položky (viz [Životní cyklus stavu](#status-lifecycle)). Nová položka začíná ve stavu **Používá se**. |

### Nákup {#purchase}

| Pole | Poznámky |
| --- | --- |
| **Datum nákupu** | Kdy jste věc koupili. Nesmí být v budoucnosti. Pokud ho neznáte, nechte ho prázdné. |
| **Prodejce** | Obchod nebo člověk, od kterého jste věc koupili, vybraný z [prodejců](../sellers/) vaší skupiny. Chcete-li přidat nového prodejce, aniž byste opustili formulář, zvolte **Nový prodejce** na konci seznamu. |
| **Původní cena** | Kolik jste zaplatili, v původní měně nákupu. Pokud ji neznáte, nechte ji prázdnou; pokud byla věc zdarma, zadejte **0**. |
| **Aktuální hodnota** | Aktuální prodejní nebo pojistná hodnota v měně skupiny. Pokud ji neznáte, nechte ji prázdnou. |
| **Sériové číslo** | Najdete ho na štítku zařízení nebo na obalu. |

Pokud je původní cena v jiné měně, než má vaše skupina, objeví se další pole
pro **přepočtenou původní cenu** v měně skupiny; viz
[Ceny a měny](#prices-and-currencies).

### Záruka {#warranty}

| Pole | Poznámky |
| --- | --- |
| **Záruka vyprší dne** | Pokud záruka není, nechte pole prázdné. Inventario vám pošle e-mail 60, 30 a 7 dní před tímto datem, pokud jste v části **Předvolby → Oznámení** nezvolili jiné dny. |
| **Poznámky k záruce** | Registrační číslo, prodloužená záruka, kontakt a podobně. |

Odznak stavu průběžně ukazuje, jak se záruka zobrazí v seznamu: **Aktivní**,
**Brzy vyprší** nebo **Vypršela**. Celý postup práce se zárukami popisuje
stránka [Záruky, zápůjčky a údržba](../warranties-loans-maintenance/).

### Doplňky {#extras}

| Pole | Poznámky |
| --- | --- |
| **Poznámky** | Tipy k údržbě, modely filtrů, cokoli užitečného. |
| **Štítky** | Vyberte ze seznamu, nebo napište vlastní a stiskněte Enter nebo čárku. Viz [Štítky](../tags/). |
| **Další sériová čísla** | Pro produkty z více dílů, které jich mají několik. |
| **Čísla dílů** | Čísla dílů výrobce, užitečná při objednávání náhradních dílů. |
| **Vlastní pole** | Vlastní pole vaší skupiny, pokud nějaká má. Chcete-li jedno vyplnit, zvolte **Přidat pole**. Viz [Vlastní pole](../custom-fields/). |

### Soubory {#files}

Připojte cokoli, co s položkou souvisí: fotky, účtenky, návody. Přetáhněte
soubory do oblasti pro přetažení, nebo je vyberte kliknutím. Inventario každý
soubor podle jeho typu zařadí do kategorie **Obrázky**, **Dokumenty** nebo
**Ostatní**; kategorii souboru můžete později změnit na stránce jeho detailu.
Soubory jsou vždy nepovinné a můžete je přidat kdykoli. Více na stránce
[Soubory a fotky](../files-and-photos/).

Každý soubor má název a štítky. Výchozí název je název souboru bez přípony
(`receipt` pro `receipt.pdf`); chcete-li soubor pojmenovat jinak, přepište
ho. Štítek a název označené jiskrou navrhla funkce
[Vyplnit pomocí AI](#fill-with-ai). V dialogu **Přidat položku** se soubory
a jejich názvy uchovávají se zbytkem formuláře, takže o ně nepřijdete ani po
novém načtení stránky. Soubory, které přidáte při úpravě položky, se
neuchovávají: po novém načtení je přidejte znovu.

Soubory, které už jsou uložené s konceptem, jsou uvedené v části **Uloženo
s konceptem**, každý se svým názvem a štítky, například těmi, které mu dala
[dávka souborů](#add-items-from-files). Tam je také můžete změnit: štítek se uloží,
jakmile ho přidáte nebo odeberete, název, jakmile opustíte pole. Název, který
vymažete, se vrátí na název souboru.

Když kliknete na **Přidat položku**, nejdřív se jeden po druhém nahrají
soubory a položka se vytvoří, až když jsou nahrané všechny. Dialog zůstane
po tu dobu otevřený: tlačítko ukazuje průběh nahrávání (**Nahrávám 1 z 3…**) a každý
soubor ukazuje, zda se nahrává, je nahraný, nebo nahrání selhalo. Dokud
nahrávání neskončí, nemůžete měnit formulář ani zavřít dialog. Pokud během
nahrávání souborů opustíte stránku, například tlačítkem Zpět v prohlížeči,
nahrávání se po právě nahrávaném souboru zastaví a položka se nevytvoří. Až
příště otevřete **Přidat položku**, formulář bude obsahovat, co jste zadali,
a tlačítko **Přidat položku** naváže nahráním souborů, které ještě chybí. Jakmile jsou
soubory nahrané a položka se vytváří, opuštění stránky vytvoření nezastaví
a položka může vzniknout i tak. Než ji přidáte znovu, podívejte se po ní
v seznamu položek.

- Pokud se soubor nepodaří nahrát, položka se nevytvoří. Dialog soubor
  pojmenuje, označí ho jako **Nahrání selhalo** a zachová vše, co jste
  zadali. Soubory, které se nahrát podařilo, se přesunou do seznamu
  **Uloženo s konceptem**. **Zkusit znovu** pokračuje odtud: nahraje jen
  soubory, které ještě chybí, a pak vytvoří položku. Soubory znovu vybírat
  nemusíte.
- Soubor se nahraje podruhé, když jeho první nahrání dorazilo na server, ale
  odpověď ne, například při přerušeném spojení. První kopie pak zůstane na
  stránce [Soubory](../files-and-photos/) bez položky; tam ji můžete smazat.
- Pokud jsou soubory nahrané, ale položku nelze vytvořit, dialog to oznámí
  a **Zkusit znovu** ji vytvoří s už nahranými soubory.
- U nové položky soubory čekají v konceptu, dokud položka nevznikne, takže
  když se **Přidat položku** nezdaří, zůstane tento koncept ve
  [Schránce](../inbox/). Pokud dialog zavřete tlačítkem **Zahodit**, koncept
  se smaže a soubory, které dialog nahrál, půjdou do [Koše](../trash/),
  stejně jako soubor, který ze seznamu odeberete poté, co byl nahraný.
  Koncept, který jste mezitím sami uložili, ze Schránky nebo v jiném
  zařízení, zůstane.
- Když dokončujete uložený koncept a **Přidat položku** se nezdaří, zůstanou
  hodnoty konceptu tak, jak byly naposledy uložené. Soubory, které se při tom
  nahrály, zůstanou u konceptu v části **Uloženo s konceptem**, kde je můžete
  odebrat; **Zahodit změny** je neodebere.

Když při úpravě položky kliknete na **Uložit změny**, nejdřív se jeden po
druhém nahrají nové soubory a připojí se k položce; vaše změny se uloží, až
když jsou u ní všechny. Dialog zůstane po tu dobu otevřený a ukazuje stav
každého souboru, stejně jako u **Přidat položku**.

- Pokud se nahrání souboru nezdaří, vaše změny se zatím neuloží. Dialog soubor pojmenuje,
  označí ho jako **Nahrání selhalo** a zachová, co jste zadali. Soubory, které
  se nahrát podařilo, už jsou u položky a ze seznamu zmizí. **Zkusit znovu**
  pokračuje soubory, které ještě chybí, a pak uloží vaše změny.
- Soubor, který byl nahraný, ale nepodařilo se ho k položce připojit, půjde do
  [Koše](../trash/), když dialog zavřete bez opakování nebo soubor ze seznamu
  odeberete.
- Během nahrávání souborů a ukládání úprav nechá tlačítko **Zpět** v rámci
  Inventaria editor otevřený. Pokud se uložení nezdaří, **Zahodit** ponechá
  u položky soubory, které už k ní byly připojené.

## Množství a sady {#quantity-and-bundles}

Množství musí být aspoň **1**. Když nastavíte množství větší než 1, stane se
z položky **sada** a sledování po jednotlivých kusech se vypne.

:::caution[Sady nelze sledovat po kusech]
Sady nepodporují sledování **záruky**, **zápůjček** ani **servisu**. Pokud
cokoli z toho potřebujete pro jednotlivé kusy, rozdělte sadu na samostatné
položky.
:::

## Ceny a měny {#prices-and-currencies}

Inventario sleduje dvě ceny: **Původní cenu** (kolik jste zaplatili, v její
vlastní měně) a **Aktuální hodnotu** (prodejní nebo pojistnou hodnotu v měně
vaší skupiny).

Když je původní cena v jiné měně, než je měna skupiny, formulář ukáže
upozornění *„Skupina používá [měna]…“* a požádá vás, abyste vyplnili aspoň
jedno z těchto polí:

- **Přepočtená původní cena**: kolik jste zaplatili, vyjádřeno v měně
  skupiny.
- **Aktuální hodnota**: v měně skupiny.

:::note
Když vyplníte jedno z nich, bude možné položku vykazovat v měně vaší skupiny,
což je důležité pro [Sestavy a analýzy](../reports/). Kde se nastavuje měna
vaší skupiny, popisuje oddíl [Měna skupiny](../groups-and-sharing/#the-group-currency).
:::

### Neznámá částka není nula {#unknown-is-not-zero}

Každou cenu i datum nákupu můžete nechat prázdné, u dokončené položky stejně
jako u konceptu. Prázdné pole znamená, že hodnotu neznáte. **0** znamená, že
víte, že byla nulová.

- **Dárek** nebo zděděná věc: nechte datum nákupu a původní cenu prázdné.
  Pokud víte, jakou má věc hodnotu, zadejte jen **Aktuální hodnotu**.
- Věc **zdarma**: jako původní cenu zadejte **0**.
- Cena v jiné měně si vyžádá přepočtenou cenu nebo aktuální hodnotu, jen
  když je původní cena známá. **0** se počítá jako částka.

Na stránce položky, v seznamech a v sestavách se neznámá cena nebo datum
zobrazí jako **—** a nula jako nula, například **0,00 Kč**. Seznam seřazený
podle data nákupu nebo podle ceny řadí položky bez tohoto údaje na konec, ať
řadíte kterýmkoli směrem.

Součty sčítají známé ceny a uvádějí, kolik položek vynechávají. Hodnota
položky je její aktuální hodnota, nebo její nákupní cena v měně skupiny,
když aktuální hodnota není známá. Karta **Odhadovaná celková hodnota**
na stránce **Sestavy a analýzy** a **Odhad. hodnota** oblasti pak uvádějí
například „Nezahrnuje 2 položky bez hodnoty“. Když žádná z položek nemá
známou hodnotu, součet ukáže **—**, ne nulu. Položky označené jako koncept
a položky, které se už nepoužívají, se do odhadované celkové hodnoty nikdy
nezapočítávají; Sestavy a analýzy, váš profil a stránka oblasti uvádějí,
kolik jich je. Pojistná zpráva dělá u svých součtů totéž; viz
[Sestavy a analýzy](../reports/).

## Uložení jako koncept {#save-as-draft}

### Koncepty nové položky {#drafts-of-a-new-item}

Když přidáváte položku, zapněte **Uložit jako koncept**, chcete-li si ponechat
to, co máte zatím vyplněné, a dokončit to později, v tomto nebo jiném
zařízení. Na každém kroku se pak objeví tlačítko **Uložit koncept**. Uloží
formulář tak, jak je: nic není povinné, ani název, a soubory z kroku
**Soubory** se nahrají s konceptem. Koncept se ukládá pro celou skupinu, takže
ho vidí všichni její členové.

Vaše koncepty jsou uvedené ve [Schránce](../inbox/) s časem uložení a počtem
souborů. Dokud nějaké existují, řádek v horní části stránky **Všechny
položky** uvádí jejich počet a nabízí tlačítko **Otevřít schránku**.

- **Pokračovat** otevře koncept v dialogu **Přidat položku** s jeho hodnotami
  a soubory, na prvním kroku, ve kterém ještě něco chybí (viz
  [Dokončení konceptu](../inbox/#finish-a-draft)). Chcete-li změny uložit,
  zapněte **Uložit jako koncept** a klikněte na **Uložit koncept**; nebo
  položku dokončete a kliknutím na **Přidat položku** ji vytvořte. Soubory
  konceptu se přesunou k nové položce a koncept zmizí. Opětovné kliknutí na
  **Přidat položku** po výpadku spojení druhou položku nevytvoří.
- **Zahodit** koncept smaže. Jeho soubory, které nic jiného nepoužívá, půjdou
  do [Koše](../trash/), odkud je můžete obnovit jako samostatné soubory.
  Soubory, které jsou připojené i k něčemu jinému, zůstanou na svém místě.

Členové s rolí **Pozorovatel** koncepty vidí, ale nemohou v nich pokračovat
ani je zahodit.

Koncept není položka. Nezobrazuje se v seznamech položek, počtech, výsledcích
hledání, sestavách, uložených pohledech ani připomínkách a nikdy nevyprší.
Soubory uložené s konceptem jsou běžné soubory: najdete je na stránce
[Soubory](../files-and-photos/), kde je u nich jako připojení uvedeno
**Koncept:** a název konceptu.
[Záloha](../backup-and-restore/) celé skupiny koncepty i jejich soubory
obsahuje a obnovení zálohy je vrátí. [Smazáním účtu](../settings-and-account/)
se smažou koncepty, které jste založili; jejich soubory zůstanou jako
samostatné soubory.

Pokud někdo uloží stejný koncept v jiném zařízení poté, co jste ho otevřeli,
uložení vašeho konceptu jeho verzi nepřepíše. Dialog oznámí, že se koncept
změnil, a nabídne **Načíst novější verzi** nebo **Uložit jako nový koncept**.
Nový koncept dostane i soubory uložené se starým; starý koncept si je ponechá
také.

Pokud byl koncept dokončen nebo zahozen poté, co jste ho otevřeli, v jiném
zařízení nebo na jiné kartě, **Uložit koncept** ani **Přidat položku** do něj
neuloží a dialog to oznámí.
**Uložit jako nový koncept** zachová, co jste zadali, jako samostatný koncept.
U konceptu, ze kterého se stala položka, přejde **Otevřít položku** místo
toho na tuto položku a to, co jste zadali v dialogu, zahodí. Dokončený
koncept se do Schránky nevrátí.

Koncept si pamatuje [prodejce](../sellers/), kterého jste vybrali. Pokud
tohoto prodejce někdo smaže dřív, než koncept dokončíte, pole **Prodejce** to
oznámí a položka se nepřidá, dokud nevyberete jiného prodejce nebo pole
nevymažete.

Totéž platí pro [typ položky](../item-types/). Pokud někdo smaže typ, který
koncept uvádí, **Uložit koncept** i **Přidat položku** to oznámí u pole
**Typ** a ani jedno se neprovede, dokud nevyberete jiný typ.

### Koncepty existující položky {#drafts-of-an-existing-item}

Když upravujete položku, přepínač **Uložit jako koncept** označí jako
nedokončenou samotnou položku. Taková položka má v seznamech odznak
**Koncept**. Také se u ní vynechává kontrola, zda má cena v jiné měně částku
v měně skupiny. Neznámé datum nákupu nebo cena z položky koncept nedělají:
tato pole můžete nechat prázdná i u dokončené položky.

Pokud jste při přidávání své první položky na veřejné úvodní stránce nechali
zapnuté **Uložit jako koncept**, položka, která se otevře po přihlášení, už
je ve vaší skupině. Zkontrolujte údaje a v horní části položky zvolte
**Označit jako zkontrolovanou**. Položka zůstane otevřená, ponechá si své
fotky a přijde o odznak **Koncept**. Kontrolu můžete vrátit zpět
v potvrzovací zprávě.

Chcete-li položku později najít, zvolte na stránce **Všechny položky**
**Zobrazit skryté položky**, nebo ve [Schránce](../inbox/#review-an-item)
otevřete **Ke kontrole**. Položka označená jako koncept je ve výchozím
seznamu skrytá. Pokud je jedinou skrytou shodou, seznam ji jmenovitě uvede.
**Zobrazit skryté položky** zachová vaše hledání a filtry a zahrne i položky,
které se už nepoužívají. Chcete-li místo toho pokračovat v nedokončeném
formuláři **Přidat položku**, použijte **Koncepty** ve Schránce.

### Uloženo v tomto zařízení {#saved-on-this-device}

Dokud je dialog **Přidat položku** otevřený, to, co píšete, a soubory, které
přidáváte, se uchovávají i v tomto prohlížeči, takže o ně nepřijdete po
novém načtení ani po zavření karty. Tato kopie zůstává jen v tomto zařízení;
chcete-li pokračovat v jiném zařízení, uložte koncept. Uchovává se pro vás
a pro skupinu, ve které jste dialog otevřeli: kdokoli jiný, kdo se v tomto
prohlížeči přihlásí, začne s prázdným formulářem, a odhlášením se kopie
odstraní.

- Pokud koncept nelze uložit, například když jste offline, dialog to oznámí
  a vaše zadání ponechá v tomto zařízení. Až budete znovu online, klikněte na
  **Zkusit znovu**. Soubor, který už byl nahraný, se znovu nenahrává.
- **Přidat položku** nahrává soubory do konceptu stejným způsobem, než
  položku vytvoří, a to, co jste zadali, ponechá v tomto zařízení, dokud
  položka neexistuje, takže při neúspěšném nahrání o nic nepřijdete.
- Když se dialog otevře se zadáním uchovaným v tomto zařízení, které ještě
  není uložené jako koncept, upozorní na to poznámka **Obnoveno z tohoto
  zařízení**.
- Dialog ukládá svůj koncept do skupiny, ve které jste ho otevřeli. Koncept,
  jeho uložené soubory a to, co dialog ještě odesílá, když ho opustíte,
  například tlačítkem **Zpět** v prohlížeči, zůstanou v této skupině, i když
  mezitím přepnete do jiné skupiny.

:::tip[Práci omylem neztratíte]
Pokud se pokusíte zavřít dialog s neuloženými změnami, Inventario se zeptá,
zda chcete **Uložit jako koncept**, **Zahodit**, nebo **Pokračovat
v úpravách**. **Uložit jako koncept** uloží koncept, jak je popsáno výše.
Když pokračujete v konceptu, **Zahodit změny** zahodí jen to, co jste od
posledního uložení změnili; soubory, které **Přidat položku** už do konceptu
nahrálo, u něj zůstanou. **Zahodit** také přesune do [Koše](../trash/)
soubory, které dialog nahrál pro položku, kterou nevytvořil.
:::

## Stránka s detailem položky {#the-item-detail-page}

V **Rychlém náhledu** zůstávají při posouvání nahoře název a stav. Pod nimi
jsou nejdřív fotky položky: [titulní fotka](#the-cover-photo) přes celou šířku
panelu, neoříznutá, s malými náhledy ostatních fotek podél jejího spodního
okraje. Za fotkou následují **Zobrazit všechny podrobnosti** a **Upravit**,
které po odjetí fotky zůstanou nahoře pod názvem. Položka bez fotky má místo
toho vedle názvu ikonu svého typu a pod ní **Zobrazit všechny podrobnosti**
a **Upravit**. Pokud položka nemá oblast, přiřaďte ji volbou **Umístit do
umístění**. Křížek × uvnitř návrhu ho pro tuto návštěvu skryje. Křížek ×
nahoře Rychlý náhled zavře a vrátí vás do seznamu.

![Rychlý náhled s titulní fotkou, náhledy dalších čtyř fotek podél jejího spodního okraje, tlačítky Zobrazit všechny podrobnosti a Upravit pod ní a vlastnostmi položky](../../../assets/screenshots/item-quick-view.png)

Volbou **Zobrazit všechny podrobnosti** otevřete celou stránku se všemi
kartami. Tlačítko **Zpět** v prohlížeči vás pak jedním krokem vrátí do
seznamu. **Vpřed** znovu otevře celou stránku. Odkaz otevřený na nové kartě
vede rovnou na celou stránku.

Na úzké obrazovce se řada karet posouvá do strany samostatně, zatímco zbytek
stránky zůstává na místě. Šipka na kterémkoli konci řady ukazuje, že jsou tam
další karty; dostanete se k nim přejetím řady nebo klepnutím na šipku.
Na klávesnici se mezi kartami pohybujete šipkami vlevo a vpravo a klávesami
**Home** a **End**.

Když má položka fotku, je její [titulní fotka](#the-cover-photo) vedle názvu
a hlavních údajů (na telefonu nad nimi). Když má položka víc než jednu fotku,
odznak na titulní fotce ukazuje jejich počet. Kliknutím na titulní fotku nebo
stiskem Enter na ní ji otevřete na celou obrazovku; fotkami položky listujete
šipkami na obrazovce nebo klávesami šipek vlevo a vpravo, klávesou Esc
zobrazení zavřete. Položka bez fotky místo ní ukazuje ikonu svého typu.

![Stránka s detailem položky s titulní fotkou, hlavními údaji, řadou karet a kartou Připomínky pod podrobnostmi](../../../assets/screenshots/item-detail.png)

- **Podrobnosti**: název, stav, typ, umístění a oblast, ceny, prodejce,
  sériová čísla, čísla dílů, odkazy, štítky, poznámky a data, a za nimi
  **Připomínky** položky (viz
  [Připomínky položek](../warranties-loans-maintenance/#item-reminders))
  a její historie. Položka vytvořená z
  [dokumentu, který poslal jiný systém](../documents-from-other-systems/), má
  navíc řádek **Zdroj**, který uvádí systém a odkazuje na dokument v něm.
  Kliknutím na štítek, prodejce, oblast nebo typ (pod názvem) otevřete
  stránku **Všechny položky** filtrovanou jen podle této hodnoty, včetně
  skrytých položek.
- **Záruka**: konec platnosti, poznámky a údaj, kolik času zbývá. Viz
  [Záruky, zápůjčky a údržba](../warranties-loans-maintenance/).
- **Soubory**: všechny soubory připojené k této položce, které lze filtrovat
  podle **Vše**, **Obrázky**, **Dokumenty**, **Faktury** nebo **Ostatní**,
  s přepínačem mřížky a seznamu.
- **Zápůjčka**: zapůjčení položky a sledování jejího vrácení.
- **Servis**: odeslání položky do opravy a sledování jejího vrácení.
- **Spotřební materiál**: spotřební materiál spojený s položkou.
- **Údržba**: plán a historie údržby.

Karty **Záruka**, **Zápůjčka**, **Servis** a **Údržba** chybí, když vaše
skupina danou sekci skrývá, ledaže položka má záruku, zápůjčku, servis
nebo plán údržby.

![Karta Soubory položky s připojenou fotkou, akcemi nahrání a připojení a přepínačem mřížky a seznamu](../../../assets/screenshots/item-files.png)

V části [Odkazy na dokumenty](../files-and-photos/#link-an-external-document)
na kartě **Soubory** můžete přidat dokument z Paperless-ngx nebo jiného systému.

Záhlaví navíc obsahuje:

- **Upravit** otevře editor na celé stránce (viz
  [Úprava položky](#edit-an-item)).
- **Změnit stav** nabídne změny stavu, které položka umožňuje (viz
  [Životní cyklus stavu](#status-lifecycle)). Má ho i Rychlý náhled.
- **Pojistný report** a **Tisk**: zobrazení k tisku (viz
  [Sestavy a analýzy](../reports/) a [Tisk položky](#print-an-item)).
- **Vytisknout štítek** (tlačítko s QR kódem): štítek pro tuto položku (viz
  [Inventární čísla a QR štítky](#asset-ids-and-qr-labels)).
- **Přesunout do jiné skupiny** (tlačítko se dvěma šipkami): viz
  [Přesun položky do jiné skupiny](#move-an-item-to-another-group).
- **Smazat**: přesune položku spolu se soubory připojenými jen k ní do
  [Koše](../trash/), odkud ji můžete do 30 dní obnovit. Soubor, který je
  připojený i k jiné položce, umístění nebo oblasti, tam zůstane.

Sekce **Historie** uvádí každou změnu (kdo, kdy a co), včetně změn stavu,
změn ceny, přesunů, změn titulní fotky a změny [prodejce](../sellers/).
Uložení, které mění několik věcí, ukáže jeden řádek za každou změnu stavu,
ceny, oblasti nebo titulní fotky a ještě jeden řádek za ostatní pole, která
změnilo, například název nebo typ.

**Datum přidání** je den, kdy byla položka přidána, a **Naposledy upraveno**
den, kdy se naposledy změnila, obojí v UTC, ve stejném časovém pásmu jako časy v Historii.
Za změnu se počítá každá úprava, stejně jako
[hromadná změna](#select-and-change-items-in-bulk) a
[**Označit jako zkontrolovanou**](../inbox/#review-an-item); přejmenování
nebo smazání štítku, který položka nese, nikoli.
Položka bez data přidání ho dostane z řádku **Položka přidána** ve své
Historii při spuštění serveru. Položka bez tohoto řádku zůstane
s prázdným polem Datum přidání. Prázdné pole Naposledy upraveno zůstane
prázdné až do příští změny položky.
[Obnovená](../backup-and-restore/) položka si ponechá data, která nese její
záloha, a datum, které v záloze chybí, se nastaví na den obnovení. Výjimkou je
obnovení, které se slučuje s položkou, kterou už máte: když záloha nemá datum
přidání, položka si ponechá svoje, nebo zůstane bez něj, pokud ho neměla.

:::note
Sledování zápůjček, servisu a spotřebního materiálu je k dispozici jen
u položek o jednom kusu, ne u sad.
:::

### Tisk položky {#print-an-item}

**Tisk** otevře položku na jedné stránce k tisku: její název se značkou
a modelem, základní údaje (oblast, množství, stav, sériové číslo a každé
vlastní pole, pro které má položka hodnotu), údaje o nákupu s prodejcem a její
štítky, další sériová čísla, čísla dílů a poznámky. Značka, model, prodejce
nebo vlastní pole, které položka nemá, se vynechají. Kliknutím na **Tisk**
nahoře stránku vytisknete nebo uložíte jako PDF; tlačítka se
nevytisknou.

![Zobrazení položky k tisku se značkou a modelem, základními údaji s vlastními poli, údaji o nákupu s prodejcem a doplňky](../../../assets/screenshots/item-print.png)

## Úprava položky {#edit-an-item}

V Rychlém náhledu nebo na stránce položky zvolte **Upravit**. Obojí otevře
stejný formulář na celé stránce. Do záložek si můžete uložit i adresu
položky doplněnou o `/edit`.

Formulář seskupuje související pole.

- **Identita**: název, značka, model, krátký název, množství, typ a sériové
  číslo. Značka nabízí značky, které vaše skupina už používá, stejně jako ve
  formuláři krok za krokem.
- **Umístění**: umístění a oblast. **Vymazat umístění** ponechá položku
  nezařazenou. Pokud místo ještě neexistuje, vlastníci a správci zvolí na
  konci seznamu **Nové umístění** nebo **Nová oblast** (viz
  [Vytvoření místa z položky](../locations-and-areas/#create-a-place-from-an-item)).
- **Nákup**: datum nákupu, prodejce, původní cena a její měna a aktuální
  hodnota. U ceny v jiné měně se vyžaduje i přepočtená cena v měně skupiny.
- **Záruka**: datum konce záruky a poznámky. Sada nemá záruku, takže u ní
  tato pole zůstávají prázdná.
- **Poznámky a štítky**: poznámky a všechny štítky vaší skupiny jako řada
  tlačítek. Kliknutím na štítek ho přidáte, dalším kliknutím ho odeberete.
  Chcete-li přidat štítek, který skupina ještě nemá, napište ho do pole pod
  štítky a stiskněte Enter nebo **Přidat**.
- **Vlastní pole**: pokud má skupina [vlastní pole](../custom-fields/), ta,
  pro která má položka hodnotu, a **Přidat pole** pro ostatní.

![Pole nákupu ve světlém a tmavém motivu s původní cenou v USD a aktuální hodnotou v českých korunách](../../../assets/screenshots/item-edit-fields.png)

**Uložit změny** a **Zrušit** zůstávají při posouvání dole. Z Rychlého
náhledu vás vrátí do seznamu. Z celé stránky položky vás vrátí na kartu, na
které jste byli. Pokud jste editor otevřeli přímo, přejdete na celou
stránku položky.

Když odcházíte s neuloženými úpravami, zvolte **Uložit**, **Zahodit**, nebo
**Pokračovat v úpravách**. To platí i při přepnutí skupiny, přechodu na
výsledek hledání nebo použití šipky zpět či tlačítka **Zpět** v prohlížeči
v rámci Inventaria. Při novém načtení nebo zavření karty si potvrzení vyžádá
prohlížeč.

Odkazy, další sériová čísla, čísla dílů, stav a přepínač konceptu v tomto
formuláři nejsou. **Všechna pole** otevře dialog krok za krokem se vším, co
jste zatím zadali. Dialog stav ukazuje, ale nemění ho.
Pokud dialog po provedení změn zavřete, **Zahodit** ponechá úpravy, které jste
v hlavním formuláři udělali před otevřením dialogu **Všechna pole**. Uložení v dialogu
uloží obě sady úprav a editor zavře.

Pokud se položka změní poté, co jste otevřeli formulář úprav, například proto,
že jí hromadná akce přidala štítek nebo ji někdo uložil v jiném zařízení,
tlačítko **Uložit změny** změny neuloží. Uložení by vrátilo to, co ukazuje formulář, a tuto
změnu by zrušilo. Formulář oznámí, že se položka od otevření změnila,
a nabídne **Načíst znovu**, které ukáže položku v aktuálním stavu; proveďte
změny znovu a uložte je. Dialog **Všechna pole** se chová stejně a požádá vás,
abyste ho zavřeli a položku načetli znovu. Neuloží se ani rychlá úprava nebo
změna stavu na stránce, která ukazuje starší verzi položky: zpráva to oznámí,
stránka ukáže položku v aktuálním stavu a můžete to zkusit znovu.

### Rychlé úpravy {#quick-edits}

Chcete-li změnit jen umístění, štítky nebo poznámky, formulář úprav
nepotřebujete. Na kartě **Podrobnosti** klikněte na tužku vedle pole **Umístění**
(na celé stránce **Oblast**), **Štítky** nebo **Poznámky**. Pole se stane
upravitelným přímo na místě; změnu ponecháte tlačítkem **Uložit**, nebo ji
zahodíte tlačítkem **Zrušit**. Zbytek položky zůstane beze změny.

**Umístit do umístění** na pruhu s výzvou k zařazení otevře stejnou rychlou
úpravu umístění.

### Návrat do seznamu {#return-to-your-collection}

**Zpět na položky** vás vrátí do seznamu, ze kterého jste položku otevřeli,
včetně jeho oblasti nebo uloženého pohledu, hledání, filtrů, řazení,
rozložení a stránky. Pokud položka pořád odpovídá, můžete pokračovat od její
karty nebo řádku.

Chcete-li projít položky označené jako koncept, aniž byste každou vybírali ze
seznamu, použijte [Kontrolovat postupně ve Schránce](../inbox/#review-the-items-one-by-one).

## Přesun položky do jiné skupiny {#move-an-item-to-another-group}

Položku můžete přesunout do jiné skupiny, do které patříte, například když se
stěhuje z domova na chatu. Na stránce položky klikněte na tlačítko
**Přesunout do jiné skupiny** (dvě šipky) vedle **Smazat**. Vyberte
**skupinu**, pak **oblast** v této skupině, nebo **Bez oblasti**, chcete-li
položku zařadit později, a klikněte na **Přesunout**. Položka se otevře ve své
nové skupině.

Vše, co k položce patří, jde s ní: její fotky a soubory, historie, zápůjčky,
servisní záznamy, údržba, připomínky a připomínky záruky. V nové skupině platí:

- **Štítky, prodejce, typ a vlastní pole** se párují podle názvu. Když
  skupina nic s tímto názvem nemá, vytvoří se v ní kopie ze staré
  skupiny.
- **Inventární číslo** zůstane stejné, pokud je toto číslo v nové skupině
  volné. Jinak položka dostane další volné číslo, takže vytiskněte nový
  štítek.
- **Soubor, který položka sdílí** s jinými věcmi ve staré skupině, například
  jedna faktura za několik položek, zůstane ve staré skupině a položka dostane
  vlastní kopii.
- **Odkazy na externí dokumenty** se přesunou s položkou. Pokud už cílová
  skupina používá stejnou adresu, položka se připojí k jejímu odkazu.
  Ostatním položkám ve staré skupině jejich odkazy zůstanou.
- **Některé hodnoty vlastních polí se zahodí:**
  - pole, které odkazuje na jinou položku staré skupiny, a odkazy z jiných
    položek staré skupiny na tuto položku;
  - pole, jehož název nová skupina už používá pro pole jiného typu, například
    pole s datem tam, kde má nová skupina textové pole;
  - pole, pro které nová skupina nemá místo, protože už má maximální počet
    vlastních polí.

  Přesun oznámí, kolik hodnot zahodil, takže po přesunu mezi skupinami, které
  používají vlastní pole odlišně, zkontrolujte pole položky.

Historie ukazuje přesun jako **Přesunuto do jiné skupiny** s názvy obou
skupin.

Pokud obě skupiny používají různé měny, dialog si vyžádá **kupní cenu**
a **současnou hodnotu** položky v měně nové skupiny. Pokud hodnotu neznáte,
nechte pole prázdné. Původní cena zůstane v měně, ve které jste platili.

Potřebujete oprávnění upravovat položky v obou skupinách: pozorovatel nové
skupiny do ní položky přesunout nemůže. Položku, která je zapůjčená nebo je
v Koši, přesunout nelze. Nejdřív ji označte jako vrácenou, nebo ji obnovte.

Jak přesunout několik položek najednou, popisuje oddíl
[Hromadný výběr a změna položek](#select-and-change-items-in-bulk).

## Inventární čísla a QR štítky {#asset-ids-and-qr-labels}

Každá položka dostane **inventární číslo**, krátké číslo, například `A-0042`. Čísla
se v každé skupině počítají zvlášť, začínají na `A-0001` a přidělují se
v pořadí, v jakém byly položky přidány. Inventární číslo je zobrazené
v horní části stránky položky vedle stavu.

- Číslo zůstává u položky, když ji upravíte nebo přesunete.
- Čísla se znovu nepoužívají, s jednou výjimkou: pokud se smaže položka
  s nejvyšším číslem, dostane toto číslo další položka, kterou přidáte.
- Položky, které existovaly před zavedením inventárních čísel, dostanou čísla
  automaticky krátce po aktualizaci serveru, v pořadí, v jakém byly přidány.
- Chcete-li najít položku podle čísla, zadejte ho do pole hledání na stránce
  **Všechny položky** nebo na stránce hledání. `A-0042`, `a-42`, `#42` a `42`
  najdou stejnou položku.

### Tisk štítků {#print-labels}

Na štítku je QR kód, inventární číslo a název položky. Naskenováním QR kódu
fotoaparátem telefonu se otevře stránka položky. Pokud v tomto telefonu
nejste přihlášeni, Inventario vás nejdřív požádá o přihlášení a pak položku
otevře.

Štítky můžete tisknout ze tří míst:

- **Jedna položka**: otevřete položku a v záhlaví klikněte na
  **Vytisknout štítek** (tlačítko s QR kódem).
- **Několik položek**: vyberte je na stránce **Všechny položky** a v liště
  hromadných akcí zvolte **Vytisknout štítky**.
- **Krabice a její obsah**: otevřete oblast a použijte tam
  **Vytisknout štítky** (viz
  [Tisk štítků oblasti](../locations-and-areas/#print-area-labels)).

Stránka se štítky ukazuje náhled ve skutečné velikosti. Vyberte
**rozvržení**:

- **Jeden štítek, 63,5 × 38,1 mm**: jeden štítek na stránku, pro tiskárnu
  štítků nebo pro ruční vystřižení.
- **Arch A4, 3 × 7 (Avery L7160)**: 21 štítků na arch A4.
- **Arch Letter, 3 × 10 (Avery 5160)**: 30 štítků na arch US Letter.

U archu nechá volba **Přeskočit pozice** první pozice prázdné, takže můžete
načatý arch vložit do tiskárny znovu. Pak klikněte na **Tisk**.

:::caution[Tiskněte ve skutečné velikosti]
V dialogu tisku nastavte měřítko na 100 % (skutečná velikost) a okraje na
žádné. Při jakémkoli jiném měřítku štítky nebudou lícovat s archem.
:::

:::note
Skenování štítků přímo v Inventariu, například pro přesun položek do oblasti,
zatím k dispozici není. Štítek otevřete aplikací fotoaparátu v telefonu.
:::

## Titulní fotka {#the-cover-photo}

Titulní fotka je obrázek, který se zobrazuje na kartě položky na stránce
**Všechny položky**, vedle podrobností na stránce položky a nahoře v Rychlém
náhledu. Pokud jste žádnou nevybrali, Inventario použije první připojenou
fotku. Chcete-li ji nastavit nebo změnit, otevřete kartu **Soubory**, najděte
požadovaný obrázek a nastavte ho jako titulní. Titulní fotku můžete také
zrušit, a pak se použije první fotka.

V Rychlém náhledu vedou podél spodního okraje titulní fotky náhledy ostatních
fotek položky. Když se do řady nevejdou, posuňte ji prstem nebo šipkami na
jejích koncích.
Klikněte na titulní fotku nebo na náhled, nebo na ně přejděte a stiskněte
Enter, a [galerie fotek](../files-and-photos/#images) se otevře na této fotce.
Titulní fotka je v galerii první a ostatní fotky následují ve stejném pořadí
jako náhledy. Při více než 25 fotkách řada ukáže 24 z nich a dlaždici **+N**,
která galerii otevře na další fotce. Klávesou Esc se vrátíte do Rychlého
náhledu na stejné místo.

Titulní fotkou může být jen obrázek připojený k položce jako jedna z jejích
fotek. Obrázek, který má položka jako dokument, například obrázek nejdřív
připojený k jiné položce a pak sem připojený jako dokument, tlačítko titulní
fotky nemá.

Inventario si od každé fotky uchovává menší kopie pro karty a stránku položky
a načítá tu, která odpovídá vaší obrazovce. Fotka, která ještě nemá kopii ve
velikosti, jakou karta potřebuje, ukazuje zástupný obrázek „generuje se“,
dokud Inventario kopii nevytvoří. Až se vrátíte do seznamu, nahradí ho fotka.

## Životní cyklus stavu {#status-lifecycle}

Každá položka má stav. Nové položky začínají ve stavu **Používá se**. Odtud
můžete položku označit jako:

| Stav | Co znamená |
| --- | --- |
| **Používá se** | Položka se aktivně používá (výchozí stav). |
| **Prodáno** | Prodali jste ji. Aplikace vás vyzve k zadání **prodejní ceny** a poznámky. |
| **Ztraceno** | Nemůžete ji najít; změnu lze později vrátit. |
| **Vyřazeno** | Trvale odebraná z inventáře. |
| **Odepsáno** | Odepsaná, obvykle pro pojištění nebo účetnictví. |
| **Darováno** | Darovali jste ji. |
| **Ukradeno** | Někdo ji odcizil; poznámka může obsahovat číslo policejního protokolu. Pro položku, kterou nemůžete najít, použijte **Ztraceno**. |

Chcete-li stav změnit, otevřete položku (na její stránce nebo v Rychlém
náhledu), zvolte **Změnit stav** a v nabídce vyberte nový stav. Nabídka
nahoře uvádí aktuální stav a každý stav má vlastní ikonu. Několik položek
najednou můžete změnit i z lišty hromadných akcí (viz
[Hromadný výběr a změna položek](#select-and-change-items-in-bulk)). Označení
položky jakýmkoli jiným stavem než Používá se otevře krátký dialog, ve kterém
zaznamenáte **datum**, nepovinnou **poznámku** a u stavu **Prodáno** i
**prodejní cenu**. Formulář úprav a dialog **Všechna pole** stav nemění
a jejich uložení zachová datum, poznámku i prodejní cenu stavu.

Jakmile je položka v jednom z těchto koncových stavů, stránka položky
i Rychlý náhled ukazují tento stav se zaznamenaným datem, poznámkou
a prodejní cenou. Chcete-li položku vrátit do aktivního používání, zvolte
**Změnit stav**, pak **Vrátit do používání** a potvrďte.

Položka v koncovém stavu nedostává e-maily s připomínkami a nezobrazuje se
na stránce Nadcházející ani v přehledu nadcházejících událostí v týdenním
souhrnu. Vrácením do stavu Používá se se obnoví připomínky, které jsou ještě
aktuální. Viz
[E-maily s připomínkami](../warranties-loans-maintenance/#reminder-emails).

## Stránka Všechny položky: hledání, filtry, řazení {#the-all-items-page-search-filter-sort}

Stránka **Všechny položky** uvádí všechny položky ve vaší skupině. Nahoře
najdete:

- **Hledání**: do pole hledání napište text a najdete položky podle názvu,
  krátkého názvu, značky, modelu, sériového čísla (včetně dalších sériových
  čísel), čísla dílu, štítku, poznámek, poznámek k záruce, poznámky ke stavu,
  textu nebo možností vlastního pole nebo inventárního čísla (`A-0042`).
  Otazník v poli ukazuje, ve kterých polích lze hledat. Viz
  [Hledání položek](#searching-for-items).
- **Typ**: filtr podle jednoho nebo více [typů položek](../item-types/) vaší
  skupiny.
- **Stav**: filtr podle stavu **Používá se**, **Prodáno**, **Ztraceno**,
  **Vyřazeno**, **Odepsáno**, **Darováno** nebo **Ukradeno**.
- **Umístění**: zúží výběr na položky v oblastech jednoho
  [umístění](../locations-and-areas/), nebo **Všechna umístění**. Nabídka
  **Oblast** pak uvádí jen oblasti tohoto umístění. Výběr umístění vypne
  filtr **Bez umístění**, protože položka bez oblasti není v žádném umístění.
- **Oblast**: zúží výběr na jednu oblast, nebo **Všechny oblasti**.
- **Prodejce**: ukáže položky koupené od jednoho nebo více
  [prodejců](../sellers/). Nabídka se objeví, jakmile má vaše skupina
  prodejce.
- **Štítky**: filtr podle štítku. Viz [Filtrování podle štítku](#filtering-by-tag).
- **Pole**: filtr podle hodnot
  [vlastních polí](../custom-fields/#find-items-by-their-custom-fields) vaší
  skupiny. Nabídka se objeví, jakmile má vaše skupina vlastní pole.
- **Záruka**: filtr podle data konce záruky: **Zbývá víc než 60 dní**,
  **Brzy vyprší** (do 60 dní), **Vypršela** nebo **Bez data konce**. Rozsahy
  se nepřekrývají. Když jsou neaktivní položky skryté, což je výchozí stav,
  první dva rozsahy uvádějí stejné položky jako **Dnes v záruce**.
- **Zapůjčeno**: ukáže jen položky, které jsou právě zapůjčené.
- **Bez umístění**: ukáže jen položky, které nejsou zařazené v žádné oblasti.
  Zapnutím se vymaže filtr **Umístění**.
- **Chybí**: ukáže položky bez fotky, bez kupní ceny nebo bez data nákupu.
  Když vyberete víc možností, najdete položky, kterým chybí všechny z nich.
  Neznámá cena nebo datum se počítá jako chybějící i poté, co byla položka
  zkontrolována; cena 0 je cena. [Schránka](../inbox/#missing-details)
  odkazuje na tyto seznamy i s jejich počty.
- **Seřadit podle**: **Název**, **Datum přidání**, **Datum nákupu**,
  **Aktuální hodnota**, **Původní cena**, **Množství** nebo jedno z vlastních
  polí vaší skupiny. Položky s neznámým datem, cenou nebo hodnotou vlastního
  pole jsou při obou směrech řazení na konci.
- **Vymazat filtry**: odebere všechny filtry i hledání a znovu skryje
  neaktivní položky. Řazení a zobrazení zůstanou.
- **Skrýt neaktivní / Zobrazují se neaktivní**: přepíná mezi výchozím
  seznamem a seznamem, který zahrnuje i položky označené jako koncepty
  a položky v koncovém stavu.

Tři tlačítka vpravo na panelu nástrojů přepínají zobrazení (na telefonu to
dělá nabídka řazení a zobrazení):

- **Karty s fotografiemi** (výchozí): karta pro každou položku s titulní
  fotkou nahoře, pod ní název, oblast, stav, štítky, datum nákupu a hodnota.
  Mřížka pojme na široké obrazovce až šest karet v řadě.
- **Kompaktní karty**: miniatura vedle názvu, oblasti a hodnoty. Místo řádku
  s oblastí se může zobrazit shoda z hledání. Šipkou dolů pod **Detail**
  zobrazíte celý text, zkontrolujete označení stavu nebo uvidíte štítky
  a datum nákupu.
- **Seznam**: jeden řádek na položku. **Sloupce** přidá až čtyři vlastní pole
  vaší skupiny. Na úzkých obrazovkách se oblast, hodnota a stav přesunou pod
  název položky. Vlastní pole, která potřebují víc místa, se zobrazí se svými
  popisky pod řádkem.

V každém zobrazení vyberte kartu nebo řádek pro **Rychlý náhled**, nebo
zvolte **Detail** a přejděte rovnou na stránku položky. Oba odkazy lze otevřít
i na nové kartě. Zaškrtávacím políčkem vyberete položky pro hromadné akce.
Tlačítko Zpět v prohlížeči vás vrátí ke stejnému hledání a stránce. Tyto
ovládací prvky fungují i uvnitř [oblasti](../locations-and-areas/), jen bez
filtrů **Umístění**, **Oblast**, **Bez umístění** a nabídky **Pohledy**.

Když je položek víc než 24, volba **Položek na stránku** pod seznamem nabízí
**24**, **48** nebo **96** položek na stránku. Inventario si zobrazení
a velikost stránky pamatuje v tomto zařízení. Nastavení **Výchozí zobrazení**
v [Předvolbách](../settings-and-account/) určuje zobrazení, dokud si tady
nevyberete jiné, a jeho změna v Předvolbách tuto volbu zruší v zařízení,
ve kterém ho měníte. Jiná velikost stránky než 24 je součástí adresy URL
stránky, takže stránka uložená do záložek nebo sdílená ukazuje stejné
položky v jakémkoli zařízení.

**Pohledy** vedle tlačítek zobrazení uloží aktuální filtry pod zvoleným názvem; viz
[Uložené pohledy](#saved-views).

### Na telefonu {#on-a-phone}

Na úzké obrazovce panel nástrojů obsahuje pole hledání a jednu řadu tlačítek:

- **Filtry** otevře ze spodní části obrazovky panel s filtry uvedenými výše
  a s přepínačem **Skrýt neaktivní**. Každý filtr se použije hned, jak ho vyberete,
  a tlačítko dole na panelu ukazuje, kolik položek odpovídá. Panel zavřete
  tímto tlačítkem, tlačítkem zavření nebo klávesou Escape. Zavřít ho můžete i gestem
  zpět nebo tlačítkem **Zpět** v prohlížeči; zůstanete pak v seznamu
  s vybranými filtry. Když jsou nějaké filtry použité, tlačítko **Filtry**
  ukazuje jejich počet.
- Použité filtry se zobrazí jako čipy pod touto řadou, například
  **Používá se** nebo **Zapůjčeno**. Klepnutím na čip daný filtr odeberete,
  tlačítkem **Vymazat filtry** odeberete všechny i s hledáním.
- Tlačítko **Pohledy** na stránce Všechny položky ukazuje ikonu záložky,
  dokud není otevřený uložený pohled; pak ukazuje název pohledu.
- Tlačítko se šipkami otevře nabídku řazení a zobrazení: **Seřadit podle**,
  **Pořadí** (**Vzestupně** nebo **Sestupně**), tři zobrazení a v zobrazení
  Seznam **Sloupce vlastních polí**, které se mají zobrazit, pokud má vaše
  skupina vlastní pole.

:::tip[Uložte si filtrovaný pohled do záložek]
Vaše filtry a řazení jsou uložené v adrese URL stránky, takže filtrovaný
pohled můžete uložit do záložek nebo sdílet. Pokud odkaz obsahuje filtr, který
seznam neumí použít (například stav, který neexistuje), stránka uvede, kterou
část odkazu nemůže použít, a místo seznamu, který ji ignoruje, nabídne
**Vymazat filtry**.
:::

### Hledání položek {#searching-for-items}

Pole hledání na stránce **Všechny položky**, pole na stránce oblasti, stránka
hledání i okno hledání v horní části každé stránky (viz
[Vyhledávání](../getting-started/#find-anything)) hledají položky
stejně:

- **Musí se shodovat každé slovo**, a to v názvu, krátkém názvu, značce,
  modelu, sériových číslech, číslech dílů, štítcích, poznámkách, poznámkách
  k záruce, poznámce ke stavu nebo ve vlastním poli. `vrtačka garáž` najde
  položku s názvem „Vrtačka“, která má štítek „Garáž“, ale ne položku, která
  má jen jedno z obou slov.
- Frázi dejte do **dvojitých uvozovek**, aby se hledala jako celek:
  `"příklepová vrtačka"`.
- Na velikosti písmen nezáleží a slovo se shoduje kdekoli uvnitř pole:
  `1234` najde sériové číslo `SN-1234`.
- Slovo se shoduje se **štítkem** podle jeho názvu, takže hledání `křehké`
  najde položky se štítkem „Křehké“. Počítají se jen štítky položek, štítky
  souborů ne.
- Slovo, které je inventárním číslem (`A-0042`, `#42`, `42`), najde i tuto
  položku.
- Slovo se shoduje s textem [vlastního pole](../custom-fields/) a s možností
  pole s výběrem.

Když položka odpovídá podle něčeho jiného než podle názvu, řádek pod názvem
uvede podle čeho, například **Sériové číslo: SN-1234**,
**Model: SMV6ZCX42E**, **Štítek: Garáž** nebo krátký úryvek poznámek.

Stránka **Všechny položky** ve výchozím stavu skrývá položky označené jako
koncepty a položky, které se už nepoužívají. Pokud jsou skryté všechny shody,
tlačítko **Zobrazit skryté položky** je ukáže, aniž by vymazalo hledání.
[Stránka hledání](../getting-started/#find-anything) je zahrnuje od začátku,
stejně jako její odkaz na všechny odpovídající položky.

Nelze hledat v konkrétním poli, například `serial:ABC123`, ani v textu
uvnitř připojených PDF.

### Filtrování podle štítku {#filtering-by-tag}

Kliknutím na **Štítky** na panelu nástrojů otevřete seznam štítků. Každý
štítek ukazuje svou barvu a kolik položek by se zobrazilo spolu s vašimi
ostatními filtry a hledáním. Napsáním do pole nahoře najdete štítek podle
názvu.

- Prvním kliknutím na štítek zobrazíte jen položky, které ho **mají**, druhým
  jen položky, které ho **nemají** (štítek je přeškrtnutý). Třetí kliknutí ho
  z filtru odebere.
- Zvolte **Všechny štítky**, chcete-li zobrazit položky, které mají všechny
  vybrané štítky, nebo **Některý štítek**, chcete-li zobrazit položky, které
  mají aspoň jeden z nich. Volbu můžete udělat ještě před výběrem štítku;
  zůstane zachována.
- **Bez štítků** ukáže položky, které nemají žádný štítek.

Tlačítko **Štítky** ukazuje, kolik podmínek se štítky je nastaveno,
a **Zrušit výběr** dole v seznamu je odebere. Filtr podle štítku je součástí
adresy URL stránky, stejně jako ostatní filtry.

Štítky jsou odkazy. Štítek na kartě položky přidá tento štítek k filtrům,
které seznam už má: hledání i ostatní filtry zůstanou a seznam se vrátí na
první stránku. Štítek na stránce položky nebo název štítku na stránce
[Štítky](../tags/) otevře stránku **Všechny položky** filtrovanou jen podle
tohoto štítku, včetně skrytých položek.

### Uložené pohledy {#saved-views}

Uložený pohled uchovává sadu filtrů, hledání, řazení a zobrazení pod zvoleným názvem,
takže seznam, který často otevíráte, máte na jedno kliknutí.

1. Nastavte seznam podle potřeby.
2. Na panelu nástrojů klikněte na **Pohledy** a zvolte **Uložit pohled…**.
3. Pojmenujte pohled (nejvýše 60 znaků) a vyberte ikonu.
4. Zvolte, kde se má zobrazovat: **Postranní panel**, **Sestavy a analýzy**,
   nebo obojí.
5. Klikněte na **Uložit pohled**.

Pohled v postranním panelu se objeví v části **Uložené pohledy** s počtem
položek, které uvádí. Pohled na stránce **Sestavy a analýzy** dostane kartu
s tímto počtem a svými prvními pěti položkami. Počet se počítá stejně jako seznam,
takže postranní panel, přehled i otevřený pohled se shodují.

Kde se pohled zobrazuje, je vaše vlastní volba. Přidání pohledu do postranního
panelu nebo na stránku **Sestavy a analýzy** a jeho odebrání mění jen to, co
vidíte vy: každý člen si pohledy, které vidí, umisťuje sám.

Data v pohledu zůstávají relativní: pohled s filtrem záruky **Brzy vyprší**
ukazuje záruky, které končí do 60 dní ode dne, kdy ho otevřete, ne ode dne,
kdy jste ho uložili.

Když je pohled otevřený, tlačítko **Pohledy** ukazuje jeho název. Pokud
změníte filtr, řazení nebo zobrazení, tečka na tlačítku ukáže, že seznam už
pohledu neodpovídá, a nabídka **Pohledy** nabídne **Uložit změny** (pohled
aktualizuje) a **Vrátit uložené** (vrátí se k němu). **Zavřít pohled**
ponechá aktuální filtry a pohled opustí.

Pokud pohled odkazuje na umístění, oblast, štítek, prodejce,
[typ položky](../item-types/) nebo [vlastní pole](../custom-fields/), které
byly smazány, pořád se otevře a podmínku dál uplatňuje, takže ukazuje to, co
jí pořád odpovídá (u smazaného umístění, oblasti, prodejce, typu nebo pole
často nic). Tlačítko **Pohledy** ukazuje upozornění a nabídka uvádí, co už
neexistuje; na stránce **Uložené pohledy** se podmínka zobrazí jako
**Smazané umístění**, **Smazaná oblast**, **Smazaný prodejce** nebo
**Smazané pole**, případně je štítek označený **(štítek smazán)** a typ
položky **(typ smazán)**. Přejmenování slugu štítku na stránce
[Štítky](../tags/) aktualizuje pohledy, které ho používají.

**Spravovat pohledy** v nabídce **Pohledy** nebo ozubené kolo vedle
**Uložené pohledy** v postranním panelu otevře stránku **Uložené pohledy** se
všemi pohledy, které vidíte: s vašimi vlastními i se sdílenými. Každý řádek
ukazuje filtry pohledu a u pohledu ve vašem postranním panelu nebo
na stránce **Sestavy a analýzy** i počet položek. Kterýkoli z nich můžete
přidat do svého postranního panelu nebo na stránku **Sestavy a analýzy**. Pohled, který smíte
měnit, můžete také přejmenovat nebo mu změnit ikonu (**Upravit**), posunout
nahoru nebo dolů a smazat. Chcete-li změnit filtry pohledu, otevřete ho,
upravte seznam a zvolte **Uložit změny**.

Dokud nemáte žádné vlastní pohledy, nabízí stránka **Sestavy a analýzy**
několik pohledů pro začátek: **Končící záruky**, **Zapůjčené**, **Bez umístění** a **Bez
štítků**. Tlačítko **Přidat** návrh uloží do postranního panelu i na stránku
**Sestavy a analýzy**. Křížek **×** návrhy skryje.

#### Osobní a sdílené pohledy {#personal-and-shared-views}

Pohled je **osobní**: vidíte ho jen vy. Chcete-li ho ukázat všem ve skupině,
zaškrtněte při ukládání nebo úpravě **Sdílet se skupinou**. Ostatní členové
najdou sdílený pohled v nabídce **Pohledy** a na stránce **Uložené pohledy**;
v jejich postranním panelu nebo na stránce **Sestavy a analýzy** se zobrazí,
až když si ho tam přidají. Sdílení pohledu sdílí filtr, ne přístup: každý člen
vidí položky, které vidět smí. Pozorovatelé mohou mít osobní pohledy; ke
sdílení je potřeba role **Uživatel** nebo vyšší.

Své osobní pohledy můžete měnit a mazat. Sdílený pohled, který jste vytvořili,
můžete měnit, dokud máte roli **Uživatel** nebo vyšší; s rolí
**Pozorovatel** ho můžete pořád smazat. Správci a vlastníci mohou změnit nebo
smazat jakýkoli sdílený pohled. Když pohled přestane být sdílený, zmizí
z postranních panelů a přehledů ostatních členů.

Ve skupině můžete mít až 50 vlastních pohledů a skupina může mít až 50
sdílených pohledů.

Pohled používá filtry stránky Všechny položky. Odkaz, který filtruje podle
data konce záruky, nelze uložit jako pohled, protože by se toto datum nikdy
neměnilo. Pokud budoucí aktualizace přestane podporovat filtr, který pohled
používá, pohled ukáže v nabídce **Pohledy** a v postranním panelu
upozornění (**Vyžaduje úpravu**), stránka **Uložené pohledy** filtr
pojmenuje a pohled se už neotevře: seznam by tento filtr vynechal a ukázal
víc než pohled. Odkaz nebo záložka na takový pohled místo seznamu ukáže
**Tento pohled nelze otevřít**; **Zavřít pohled** ukáže seznam s filtry,
které odkaz ještě obsahuje. Pohled smažte a filtr uložte znovu. Totéž se
stane s pohledem, jehož filtr stránka, kterou máte otevřenou, ještě nezná
(novou verzi získáte novým načtením stránky), a s pohledem, který vyžadoval
smazaný štítek, když se štítek, který vylučuje, přejmenuje na slug
smazaného štítku.

Pokud se uložené pohledy nepodaří načíst, odkaz nebo záložka na pohled místo
seznamu ukáže **Tento pohled se nepodařilo načíst**, takže seznam nikdy
neukáže položky, které pohled vynechává. **Zkusit znovu** pohledy načte
znovu; **Zavřít pohled** ukáže seznam s filtry, které odkaz obsahuje.

## Hromadný výběr a změna položek {#select-and-change-items-in-bulk}

Na stránce **Všechny položky** můžete pracovat s několika položkami najednou:

1. Zaškrtněte políčko u každé požadované položky. Chcete-li vybrat vše na
   stránce, použijte **Vybrat vše viditelné**: zaškrtávací políčko v liště,
   jakmile je vybraná nějaká položka, nebo v záhlaví zobrazení **Seznam**.
2. Objeví se lišta hromadných akcí, která ukazuje, kolik položek je vybráno.
3. Zvolte akci:
   - **Přesunout…**: vyberte **cílovou oblast** a potvrďte tlačítkem
     **Přesunout položky**.
   - **Upravit**: otevře nabídku:
     - **Štítky…**: vyberte štítky v části **Přidat štítky** a v části
       **Odebrat štítky** a klikněte na **Použít**. Můžete také napsat nový
       štítek, který se přidá. Štítky, které nevyberete, zůstanou u každé
       položky tak, jak jsou, takže tato akce nikdy štítky položky
       nenahradí.
     - **Přesunout do jiné skupiny…**: vyberte skupinu a v ní oblast, stejně
       jako u [jedné položky](#move-an-item-to-another-group). Když skupiny
       používají různé měny, hodnoty každé položky ve staré měně se vymažou
       a přesun položky, jejíž jediná cena je ve staré měně, selže: přesuňte ji
       samostatně, abyste mohli zadat její hodnoty.
     - **Typ…**: vyberte jeden z [typů položek](../item-types/) vaší skupiny,
       nebo přidejte nový tlačítkem **Nový typ**, a klikněte na
       **Nastavit typ**.
     - V části **Nastavit stav** vyberte stav. **Ztraceno**, **Vyřazeno**,
       **Odepsáno**, **Darováno** a **Ukradeno** otevřou stejný dialog jako
       změna jedné položky, pro **datum** a nepovinnou **poznámku**. Položka,
       která už tento stav má, si ponechá své datum a poznámku.
       **Používá se** si vyžádá potvrzení a vymaže datum stavu, poznámku
       a prodejní cenu. **Prodáno** se nenabízí, protože každá položka
       potřebuje vlastní prodejní cenu: označujte položky jako prodané po
       jedné.
   - **Vytisknout štítky**: otevře stránku tisku se štítkem pro každou
     vybranou položku (viz [Tisk štítků](#print-labels)).
   - **Smazat**: po potvrzení přesune vybrané položky do [Koše](../trash/).
     Následující zpráva má tlačítko **Zpět**. Pokud se položka přesunula do Koše,
     ale některé její soubory ne, oznámí to druhá zpráva; tyto
     soubory zůstanou na stránce Soubory.

Výběr zůstává zachovaný, když si prohlížíte položku: otevřete její celou
stránku, vraťte se tlačítkem **Zpět** nebo **Zpět na položky** a vybrané
budou pořád stejné položky, kromě té, která byla smazána nebo už neodpovídá
filtrům. Výběr [všech odpovídajících položek](#select-every-item-that-matches)
se vrátí, jen dokud odpovídají stejné položky. Nové hledání, filtr nebo
řazení začne nový výběr, stejně jako opětovné otevření stránky
**Všechny položky** z postranního panelu.

Každá položka se změní stejně, jako kdybyste ji měnili samostatně: platí stejné
kontroly a změna se zobrazí v historii položky. Akce zapisuje jen to, co
nastavuje, takže změna, kterou někdo u jedné z položek uloží, zatímco akce
běží, například nový název nebo další štítek, zůstane zachována. Naopak
formulář úprav otevřený u jedné z položek před akcí akci nezruší: jeho
uložení se odmítne a formulář nabídne položku načíst znovu (viz
[Úprava položky](#edit-an-item)). Položka, která už má to, co nastavujete,
například štítek, který už nese, zůstane beze změny, stejně jako položka,
která nemá štítek, který odebíráte. Když se nezměnila žádná položka, zpráva
uvede, který z obou případů nastal.

### Výběr všech odpovídajících položek {#select-every-item-that-matches}

Když má seznam víc než jednu stránku, vyberte celou stránku tlačítkem
**Vybrat vše viditelné**. Lišta pak nabídne odkaz **Vybrat všech N odpovídajících
položek**, který vybere všechny položky odpovídající aktuálnímu hledání
a filtrům, na všech stránkách. **Zrušit výběr** výběr zruší.
**Vytisknout štítky** se pro tento výběr nenabízí.

Odkaz se nabízí, když odpovídá nejvýše 500 položek. Jedna akce zvládne
nejvýše 500 položek, takže když jich odpovídá víc, lišta to místo toho
oznámí: nejdřív zužte filtry. Odkaz chybí také tehdy, když Inventario
nedokázalo v danou chvíli určit, které položky odpovídají. V obou případech
můžete pořád vybírat položky po jedné nebo po celých stránkách, na každé
stránce, a pracovat s nimi.

Inventario výběr znovu zkontroluje, když akci potvrdíte. Pokud se
odpovídající položky mezitím změnily, například proto, že někdo přidal
položku nebo nějakou upravil tak, že už neodpovídá, nic se nezmění: výběr se
zruší a zpráva vás požádá, abyste zkontrolovali seznam a položky vybrali
znovu. To platí i tehdy, když odpovídá stejný počet položek jako předtím,
pokud to nejsou tytéž položky.

### Když některé položky selžou {#when-some-items-fail}

Pokud se některé položky nepodařilo změnit, dialog každou z nich uvede
s důvodem. Položky, které selhaly, zůstanou vybrané. Přesun do oblasti,
kterou někdo mezitím smazal, nezmění žádnou položku a místo toho ukáže
chybu. Kliknutím na název položky ji otevřete a opravíte, nebo kliknutím na
**Zkusit neúspěšné znovu** spustíte stejnou akci pro tyto položky znovu.

Vybrané položky se odesílají v dávkách po 100. Pokud dávka nedostane
odpověď nebo na serveru selže, její položky se uvedou jako **Možná
změněno**: Inventario nedokáže určit, zda je akce zasáhla, takže je před
opakováním zkontrolujte v seznamu. To platí i pro první dávku a pro výběr
100 a méně položek, který se odešle v jedné dávce. Po smazání se **Zpět** pokusí
obnovit i tyto položky. Položky pozdějších dávek se uvedou jako nezměněné,
protože akce skončila dřív, než se k nim dostala.

Akce se všemi odpovídajícími položkami se odešle v jednom požadavku. Pokud tento
požadavek nedostane odpověď, zobrazí se chyba a Inventario nedokáže uvést,
co se změnilo: než to zkusíte znovu, zkontrolujte seznam a po smazání
i Koš.

Výběr zrušíte zrušením zaškrtnutí položek nebo novým načtením stránky. Zruší ho také
změna hledání nebo filtru.
