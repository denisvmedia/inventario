---
title: Inventario Admin pro Android
description: Spravujte svůj server Inventario z telefonu nebo tabletu s Androidem.
sourceHash: "10bd09a94aaa068ff9115cc0b995386d1cefbdb3"
---

**Inventario Admin** je administrace serveru jako aplikace pro Android. Je pro
ty, kdo server provozují. K používání inventáře si nainstalujte
[aplikaci Inventario](../android/). Na jednom telefonu můžete mít obě.

Aplikace funguje na systému Android 8 nebo novějším. Stáhněte si soubor, jehož
název začíná `inventario-admin` a končí `-testing.apk`, z
[vydání pro Android](https://github.com/denisvmedia/inventario/releases?q=android)
novějšího než `android/v0.1.0`.

## Přihlášení {#sign-in}

1. Zadejte adresu svého serveru a klepněte na **Připojit**.
2. Přihlaste se účtem operátora a zadejte kód z ověřovací aplikace, pokud ji
   používáte. Účty k inventářům tu nefungují.

Účet operátora vytvoří na serveru příkaz `inventario backoffice bootstrap`,
popisuje ho [DEPLOYMENT.md](https://github.com/denisvmedia/inventario/blob/master/DEPLOYMENT.md).
Pokud aplikace napíše, že operátor ještě nemá nastavené dvoufázové ověření,
spusťte na serveru příkaz, který ukáže.

## Co aplikace umí {#what-you-can-do}

- **Tenanti** je seznam tenantů. Správce platformy je může přidávat, upravovat,
  pozastavit, obnovit a smazat. Stránka tenanta ukazuje jeho uživatele,
  inventáře a nastavení rozpoznávání.
- Stránka uživatele ukazuje poslední přihlášení, otevřené relace a inventáře.
  Účet tam můžete zablokovat, odblokovat nebo aktivovat. Důvod, který zadáte,
  si server uloží do auditního záznamu.
- **Inventáře** je seznam inventářů všech tenantů. V otevřeném inventáři můžete
  přidat nebo odebrat členy, změnit jejich role nebo ho smazat.
- **Selhání** je seznam úloh na pozadí, které se nedokončily. Úlohu můžete
  zkusit znovu nebo zahodit.

Pracovník podpory vidí stejné stránky, ale nemůže měnit tenanty, zahazovat úlohy
ani se přihlásit jako uživatel.

## Pohled uživatele {#see-the-app-as-a-user-does}

Správce platformy může na stránce uživatele zvolit **Přihlásit se jako
uživatel**. Aplikace pro inventáře se otevře tak, jak ji vidí daný uživatel.
Pruh nahoře ukazuje, za koho jste přihlášeni a kolik času zbývá. Přístupové
tokeny a kopie dat uživatele se vám neotevřou.

Klepnutím na **Ukončit** se vrátíte na stránku uživatele. Pokud fotky nebo
soubory ještě čekají na server, aplikace se nejdřív zeptá, protože je smaže.

## Trvalé přihlášení {#stay-signed-in}

Bez zámku aplikace trvá relace jen po dobu běhu a po zavření aplikace se
přihlásíte znovu.

Chcete-li zůstat přihlášeni, zapněte **Nastavení → Zámek aplikace**. Aplikace se
pak při spuštění a při návratu zeptá na vlastní PIN, otisk prstu nebo obličej.
Zámek funguje stejně jako v [aplikaci Inventario](../android/#app-lock). Když PIN
zapomenete, klepněte na **Zapomenutý PIN?** a odhlaste se.

Vypnutí zámku odstraní uloženou relaci. Odhlášení a změna serveru ukončí relaci
i na serveru, pokud je dostupný.

## Soukromí {#privacy}

Inventario Admin posílá přihlašovací údaje a vaše změny jen na server, který
nastavíte. Neobsahuje analytické ani reklamní SDK. Uloženou relaci chrání Android
Keystore. Ostatní platí stejně jako pro
[aplikaci Inventario](../android/#privacy).
