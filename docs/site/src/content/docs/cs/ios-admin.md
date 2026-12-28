---
title: Inventario Admin pro iPhone a iPad
description: Spravujte tenanty, uživatele, inventáře a selhání úloh na serveru Inventario.
sourceHash: "6c87c741d820118367147266336474ab69f80076"
---

**Inventario Admin** je aplikace pro provozovatele serveru. Pro svůj inventář
použijte [Inventario](../ios/). Obě aplikace můžete mít na jednom zařízení.
Otevřete pozvánku pro Inventario Admin v TestFlightu a klepněte na
**Instalovat**. Potřebujete iOS nebo iPadOS 26 či novější a server Inventario
verze v0.10.0 nebo novější.

## Přihlášení {#sign-in}

1. Zadejte adresu serveru s HTTPS a klepněte na **Připojit**. U serveru ve
   vlastní síti povolte aplikaci Inventario Admin přístup k místní síti.
   Viz [potíže s připojením](../ios/#change-servers-or-fix-a-connection).
2. Zadejte e-mail a heslo operátora a klepněte na **Přihlásit se**. S účtem
   k inventáři se do administrace nedostanete. Na výzvu zadejte kód z ověřovací
   aplikace. Pokud server vyžaduje dvoufázové ověření a ještě ho nemáte
   nastavené, spusťte na serveru příkaz zobrazený na obrazovce.

Klepnutím na své iniciály zobrazíte roli, poslední přihlášení a nastavení.

## Co můžete dělat {#what-you-can-do}

- Na kartě **Tenanti** najděte tenanta a otevřete **Uživatelé**. Vyhledejte
  uživatele podle jména nebo e-mailu a zkontrolujte poslední přihlášení,
  počet relací a členství. Volba **Zablokovat** uživatele všude odhlásí
  a zachová jeho data. Zadejte důvod pro záznam na serveru.
- Na kartě **Inventáře** otevřete inventář a zobrazte jeho tenanta, měnu
  a členy. Můžete přidat člena, změnit roli nebo odebrat přístup.
- Na kartě **Selhání** filtrujte podle tenanta nebo druhu a otevřete úlohu,
  abyste si přečetli chybu. Pokud lze úlohu spustit znovu, klepněte na
  **Zkusit znovu**.

![Stránka tenanta v Inventario Admin na iPhonu s uživateli, inventáři a nastavením rozpoznávání](../../../assets/screenshots/ios-admin-tenant.png)

Správce platformy může vytvářet a upravovat tenanty, měnit poskytovatele
rozpoznávání a zahazovat selhání. **Zahodit starší** ukáže počet selhání
před vybraným datem v UTC. Zahození je nevratné. **Pozastavit tenanta**
odhlásí všechny jeho uživatele a zachová jejich data. **Obnovit tenanta**
umožní nové přihlášení. Při smazání tenanta se trvale odstraní jeho
uživatelé, inventáře i soubory. Pro potvrzení musíte zadat jeho slug.
Pracovníci podpory tyto změny dělat nemohou ani se nemohou přihlásit jako
uživatelé.

## Aplikace očima uživatele {#see-the-app-as-a-user-does}

Na stránce aktivního uživatele může správce platformy klepnout na **Přihlásit
se jako uživatel** a volbu potvrdit. U správců systému to nejde. Změny se
skutečně provedou a server vaše kroky zaznamenává. V horním pruhu vidíte
uživatele a zbývající čas. Klepnutím na **Ukončit** se vrátíte na stránku
uživatele. Nejdřív počkejte na dokončení nahrávání. Ukončením relace se
čekající soubory odstraní. Po vypršení času relace skončí sama.

Během této relace nemůžete změnit server, odhlásit se jako uživatel, smazat
účet, spravovat přístupové tokeny ani propojení s poskytovateli nebo požádat
o kopii osobních údajů.

## Jak zůstat přihlášeni {#stay-signed-in}

Klepněte na své iniciály a zvolte **Zámek aplikace → Nastavit PIN**.
Aplikace uloží aktuální relaci, takže ji znovu otevřete pomocí PINu.
Můžete zapnout i Face ID nebo Touch ID. Vypnutím zámku odstraníte uloženou
relaci. Přihlášení platí až do zavření aplikace. Volba **Odhlásit se** a změna
serveru odstraní zámek.

## Soukromí {#privacy}

Aplikace neobsahuje analytický ani reklamní kód. Přihlašovací údaje a vaše
kroky odesílá na váš server. Adresu uchovává v klíčence zařízení a relaci
operátora tam ukládá jen při zapnutém zámku. Dočasná relace uživatele
zůstává v paměti a nikdy se neprodlužuje. Místní soubory této relace
se ukládají odděleně a po jejím skončení se odstraní. Při rozpoznávání
server předá fotky nastavenému poskytovateli. K odstranění svého účtu
k inventáři použijte [Inventario](../ios/#privacy).
