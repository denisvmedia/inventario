---
title: Android
description: Připojte telefon nebo tablet k serveru Inventario.
sourceHash: 7cfb8ef91e2e480e4aa922cb3c329a3c8a30673c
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

## Práce s inventářem {#use-your-inventory}

V části **Položky** můžete hledat podle názvu nebo inventárního čísla. Část
**Místa** ukazuje umístění a oblasti. Volba **Načíst QR štítek** otevře
položku nebo oblast aktuálního inventáře. Štítek můžete načíst fotoaparátem
nebo z fotografie. Na široké obrazovce vidíte seznam i podrobnosti vedle sebe.

V aktualizovaném rozhraní pro Android se u položky v seznamu zobrazuje
titulní fotografie, pokud je k dispozici. Jinak se zobrazí ikona typu
položky. Klepnutím na titulní fotografii v podrobnostech ji zvětšíte.

![Inventario pro Android na tabletu se seznamem položek vlevo a podrobnostmi vybrané položky s fotografií vpravo](../../../assets/screenshots/android-tablet-inventory.png)

Podrobnosti ukazují, kde je položka uložená, a její fotografie, soubory
a odkazy na dokumenty. Členové s právem úprav mohou přidávat a upravovat
položky, přesouvat je a přikládat fotografie či účtenky. Pokud se příloha
nenahraje, ale položka se už uložila, stiskněte **Zkusit znovu** ve stejném
formuláři.

Pokud se ukládání nové položky přeruší, stiskněte **Zkusit znovu** a potvrďte
uložení, než budete pokračovat v úpravách.

Na serveru v0.8.0 uživatelé s přístupem jen pro čtení vidí položku i seznam
souborů. K otevření přílohy je třeba právo úprav.

## Změna serveru a potíže s připojením {#change-servers-or-fix-a-connection}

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
