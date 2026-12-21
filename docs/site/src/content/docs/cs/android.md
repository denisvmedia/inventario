---
title: Android
description: Připojte telefon nebo tablet k serveru Inventario.
sourceHash: f7af48646fedee09ad295b624470fb95a3e2de6f
---

[Stáhněte si Inventario pro Android](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0).
Aplikace funguje na telefonech a tabletech se systémem Android 8 nebo novějším.

1. Zadejte adresu HTTPS serveru, například `https://inventory.example.org:8443`.
   Můžete vložit i celou adresu API končící na `/api/v1/`.
2. Stiskněte **Otestovat připojení**. Zkontrolujte nalezenou adresu a stiskněte
   **Použít tento server**.
3. Přihlaste se ke stávajícímu účtu a vyberte inventář. Používáte-li
   dvoufaktorové ověření, zadejte ověřovací nebo záložní kód.

Aplikace funguje s hostovanými i vlastními servery Inventario. Testy
kompatibility používají Inventario v0.8.0.

## Licence {#license}

Inventario pro Android používá [licenci PolyForm Strict 1.0.0](https://polyformproject.org/licenses/strict/1.0.0).
Text licence a oznámení třetích stran si můžete přečíst i bez připojení v části
**O aplikaci a licencích** na obrazovce připojení nebo v **Nastavení**.
Výše odkazované vydání Android v0.1.0 bylo zveřejněno pod licencí MIT.

## Přihlášení přes poskytovatele {#sign-in-with-a-provider}

Pokud server podporuje jednotné přihlášení pro Android, na přihlašovací
obrazovce se zobrazí tlačítko **Pokračovat přes** s názvem poskytovatele,
například **Pokračovat přes Authelia**. Klepněte na něj a přihlaste se
v prohlížeči. Pak klepněte na **Otevřít Inventario**. Pokud má účet Inventario
zapnuté dvoufaktorové ověření, před výběrem inventáře zadejte v aplikaci
ověřovací nebo záložní kód.

Pokud server nabízí jednotné přihlášení na webu, ale v aplikaci vidíte pouze
pole pro e-mail a heslo, ověřte si u provozovatele, zda server podporuje
jednotné přihlášení pro Android. Funkci musí podporovat server i aplikace.

## Práce s inventářem {#use-your-inventory}

V části **Položky** můžete hledat podle názvu nebo inventárního čísla. Část
**Místa** ukazuje umístění a oblasti. Volba **Načíst QR štítek** otevře
položku nebo oblast aktuálního inventáře. Štítek můžete načíst fotoaparátem
nebo z fotografie. Na široké obrazovce vidíte seznam i podrobnosti vedle sebe.

Filtrem nad seznamem vyberete oblast, typ nebo stav položky a změníte řazení.
Vlastníci a správci skupiny mohou v části **Místa** přidávat a upravovat
umístění i oblasti. Po smazání místa zůstanou jeho položky v inventáři bez oblasti.

Volbami **Zobrazit dlaždice** a **Zobrazit seznam** vedle názvu inventáře
přepnete rozvržení. Aplikace si vaši volbu zapamatuje. V obou rozvrženích
se zobrazuje titulní fotografie nebo ikona typu položky. Klepnutím na
titulní fotografii v podrobnostech ji zvětšíte.

![Inventario pro Android na tabletu se seznamem položek vlevo a podrobnostmi vybrané položky s fotografií vpravo](../../../assets/screenshots/android-tablet-inventory.png)

Podrobnosti ukazují, kde je položka uložená, a její fotografie, soubory
a odkazy na dokumenty. Členové s právem úprav mohou přidávat a upravovat
položky, přesouvat je a přikládat fotografie či účtenky. Pokud se příloha
nenahraje, ale položka se už uložila, stiskněte **Zkusit znovu** ve stejném
formuláři.

V nabídce akcí položky zvolte **Změnit stav** a zaznamenejte prodej, ztrátu
nebo jinou změnu stavu. Volbou **Připojit dokument** přidáte odkaz na externí
dokument, například z Paperless-ngx. V části **Soubory** můžete hledat a
nahrávat soubory inventáře. Volbou **Přejmenovat soubor** v nabídce změníte
jeho název. V editoru položky lze připojit i existující soubor.
V nabídce podporovaného souboru zvolte **Vyhledat položky skenováním**.
Jakmile server skenování dokončí, výsledky najdete v části **Doručené**.
Pokud skenování selže nebo nenajde žádné položky, vraťte se do části
**Soubory** a zkuste jinou fotografii nebo dokument. Koncepty se vytvářejí
podle sdíleného výběru na serveru. Pokud se výběr změní, v části **Doručené**
zkontrolujte aktuální výběr a už vytvořené koncepty.

Ve formuláři nové položky zvolte **Uložit koncept**. Později jej najdete v
části **Doručené** spolu s položkami ke kontrole a dávkami ze souborů.
V **Nastavení** zvolte **Otevřít koš** a obnovte položky nebo soubory. Volba
**Otevřít přehledy** zobrazí souhrn inventáře, počty záruk a export CSV pro
pojištění. Pokud aplikace při přípravě exportu ohlásí změnu, spusťte
export znovu.

Na tabletu najdete v levé navigaci části **Půjčeno**, **V servisu**,
**Záruky** a **Nadcházející**. Na telefonu jsou v nabídce **Další**.
Pomocí filtrů najdete výpůjčky a opravy po termínu, končící záruky i
nadcházející termíny. Klepnutím na řádek otevřete položku. V části
**Položky** uvidíte štítky výpůjček, oprav a záruk, v podrobnostech i data.

Volbou **Otevřít v prohlížeči** přejdete na správu těchto záznamů na
vašem serveru. Seznam se po návratu do aplikace obnoví.
Údržbu, sdílení a další webové nástroje najdete v
**Nastavení** pod volbou **Další nástroje inventáře**. Volba **Otevřít
celou položku na webu** v nabídce položky zpřístupní úpravy dalších polí.

Pokud se ukládání nové položky přeruší, stiskněte **Zkusit znovu** a potvrďte
uložení, než budete pokračovat v úpravách.

Uživatelé s přístupem jen pro čtení mohou procházet položky a otevírat přílohy.

## Změna serveru a potíže s připojením {#change-servers-or-fix-a-connection}

Identifikátor aplikace pro Android je nyní `uk.vojt.denis.inventario`.
Pokud máte APK z vydání `android/v0.1.0`, Android tuto verzi nainstaluje
samostatně. V nové instalaci se připojte ke svému serveru a znovu se přihlaste.

Volba **Změnit server** je v **Nastavení** a na přihlašovací obrazovce.
Aplikace používá předchozí připojení, dokud nepotvrdíte nové. Pak ukončí
předchozí relaci a vyzve vás k novému přihlášení.

- **Neplatná adresa** — zkontrolujte název hostitele, port a předponu `https://`.
- **Připojení selhalo** — ověřte Wi-Fi či VPN a zkuste server otevřít v prohlížeči.
- **Odmítnutý certifikát** — server potřebuje certifikát důvěryhodný pro Android
  a vystavený pro správný název hostitele.
- **Neočekávaná odpověď** — ověřte, že adresa vede k API Inventaria.

## Soukromí {#privacy}

Aplikace posílá přihlašovací údaje, změny inventáře a vybrané přílohy na
server, který nastavíte. Test připojení čte veřejné informace o funkcích.
QR štítky se čtou v zařízení. Klient neobsahuje analytické ani reklamní SDK.
Odkaz na dokument se otevírá ve zvoleném prohlížeči.

Relaci chrání Android Keystore. Vybrané fotografie a soubory se dočasně
ukládají v soukromém úložišti aplikace. Odhlášení nebo změna serveru odstraní
místní relaci i její dosud připravené soubory. Při otevření staženého souboru
Android umožní zvolené aplikaci k souboru přístup. Místní data lze vymazat
v nastavení Androidu.

Ukládání a uchovávání dat na serveru spravuje jeho provozovatel. O odstranění
účtu požádejte přes **Nastavení → Smazat účet** nebo podle [návodu pro web](../settings-and-account/#your-profile).
Pokud je nejdřív potřeba převést vlastnictví inventáře, kontaktujte provozovatele.
Dotazy ke klientu patří do [projektu Inventario](https://github.com/denisvmedia/inventario).
