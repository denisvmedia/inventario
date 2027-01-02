---
title: Aplikace pro iPhone a iPad
description: Připojte se k serveru Inventario, přidávejte položky fotoaparátem a pracujte se soubory na iPhonu a iPadu.
sourceHash: "69ec23836f17c46c48d6c4202efc67a2c90f9c29"
---

**Inventario** vyžaduje iOS nebo iPadOS 26 či novější a server Inventario
verze v0.10.0 nebo novější. Chcete-li si nainstalovat zkušební verzi, otevřete
na zařízení pozvánku v TestFlightu a klepněte na **Instalovat**. Nepodepsané
archivy z GitHubu nelze do telefonu ani tabletu nainstalovat. Pro provozovatele
serveru je tu také samostatná [aplikace Inventario Admin](../ios-admin/).

## Připojení a přihlášení {#connect-and-sign-in}

1. Zadejte adresu, na které Inventario otevíráte, například
   `inventory.example.org`, a klepněte na **Připojit**. Aplikace používá HTTPS.
   Adresa může obsahovat port i cestu a může končit na `/api/v1/`. Pokud máte
   server ve vlastní síti, na výzvu zařízení povolte přístup k místní síti.
2. Zadejte e-mail a heslo a klepněte na **Přihlásit se**. Pokud vás aplikace
   vyzve, zadejte aktuální kód z ověřovací aplikace nebo klepněte na **Použít
   záložní kód**. Na přihlašovací obrazovce najdete také **Vytvořit účet**
   a **Zapomenuté heslo?**.
3. Pokud se zobrazí výběr inventáře, vyberte si jeden. Později mezi inventáři
   přepnete klepnutím na svou fotku nebo iniciály. S jedním inventářem se
   rovnou otevře **Nastavení**. Máte-li jich víc, zvolte **Nastavení** v seznamu.
   Na iPadu je název otevřeného inventáře vlevo nahoře a klepnutím na něj
   zobrazíte ostatní.

Při nastavování dvoufázového přihlášení VoiceOver oznámí název QR kódu
pro ověřovací aplikaci. Popis kódu neobsahuje odkaz ani klíč k nastavení.

## Přihlášení přes poskytovatele {#sign-in-with-a-provider}

Pokud to server nabízí, klepněte na **Pokračovat přes** s názvem poskytovatele.
Dokončete přihlášení v novém okně. U serverů do verze v0.12.0 včetně klepněte
na stránce pro návrat na **Otevřít Inventario**. Pokud server podporuje
automatický návrat, okno se zavře samo. Případný druhý krok dokončete v aplikaci.

Chcete-li propojit poskytovatele se stávajícím účtem, přihlaste se nejprve
heslem. V **Nastavení** klepněte na své jméno a potom na **Propojené účty**.
U poskytovatele klepněte na **Propojit** a pokračujte stejně jako při
přihlášení. Pokud server umožňuje propojení jen na webu, použijte
[stránku účtu](../settings-and-account/#connected-accounts). Volba **Odpojit**
propojení zruší. Pokud je to váš jediný způsob přihlášení, nejdřív si nastavte
heslo nebo připojte jiného poskytovatele.

## Práce s inventářem {#use-your-inventory}

Na kartě **Položky** napište do vyhledávacího pole část názvu. Položky jsou
seskupené podle umístění a oblastí. Klepnutím na nadpis otevřete dané místo. Přes
**Filtry** můžete zúžit výběr, přepnout mezi seznamem a dlaždicemi s fotkami
nebo vypnout **Seskupit podle míst** a zobrazit jeden seznam. Dokud jsou položky
seskupené, zvolené řazení platí uvnitř každé oblasti. Seznam s více než
1 980 položkami se neseskupuje. Otevřete položku a klepnutím na fotku ji zobrazte přes celou obrazovku.
Tažením mezi fotkami přecházejte a dvěma prsty je přibližujte. Klepnutím
otevřete také účtenku nebo návod. Co můžete měnit, závisí na
[vaší roli](../groups-and-sharing/#members-and-roles).

1. Chcete-li přidat položku, na kartě **Položky** klepněte na tlačítko
   fotoaparátu a povolte k němu přístup. Pořiďte jednu či více fotek.
   Klepněte na tlačítko s jejich počtem, například **Použít 2 fotky**.
   Pokud chcete začít bez fotky, podržte tlačítko fotoaparátu a zvolte **Ručně**.
2. Pokud server nabízí rozpoznávání, zkontrolujte navržené hodnoty. Zadejte
   název, vyberte umístění a klepněte na **Uložit**. Přes **Uložit koncept**
   můžete položku dokončit později na kartě **Doručené**.
3. Na stránce položky přes **Půjčit** zaznamenejte, kdo si ji půjčil. Pro
   opravu zvolte **Servis**, pro pravidelnou péči **Naplánovat údržbu**.
   Na kartě **Aktivita** najdete blížící se termíny. Na kartě **Místa**
   otevřete umístění a oblast a podívejte se, co tam máte.

Pokud chcete odebrat právě přidanou fotku, klepněte na × na její
miniatuře. U fotek uložených v konceptu se po jeho opětovném otevření
× nezobrazuje. Ve fotoaparátu VoiceOver u tlačítka pro odebrání přečte
číslo fotky. Ve formuláři položky přečte pořadí a název souboru, takže
rozlišíte i dva soubory se stejným názvem.

Na kartě **Soubory** najdete fotky i dokumenty. Dlouhé názvy souborů se
na dlaždicích zalomí na více řádků při každé velikosti písma. Ve verzi
v0.10.0 můžete hledat podle názvu souboru. Od verze v0.11.0 můžete hledat
i podle názvu položky nebo místa a změnit druh souboru. Na kartě **Doručené**
zkontrolujte položky vytvořené ze skenů.

![Na iPhonu se v mřížce souborů zobrazuje celý název servisní příručky ke kolu na čtyřech řádcích](../../../assets/screenshots/ios-files.png)

Chcete-li upravit seznam možností, otevřete **Nastavení → Vlastní pole**
a vyberte pole. Možnost přejmenujete přímo v jejím řádku. V nabídce vedle
názvu zvolte **Posunout nahoru** nebo **Posunout dolů**. Při přejmenování
nebo přesunu zůstane možnost u položek vybraná. Do pole **Přidat možnosti**
zadejte každou novou možnost na samostatný řádek. Pokud možnost smažete
a její název zadáte znovu, vznikne nová možnost. Než aplikace vymaže
hodnoty u položek, požádá vás o potvrzení.

V **Nastavení** zvolte **Motiv** pro světlý nebo tmavý vzhled či vzhled podle
zařízení. **Jazyk** otevře nastavení této aplikace v zařízení. Aplikace
podporuje angličtinu, češtinu a ruštinu.

## Tisk štítků a přehledů {#print-labels-and-reports}

Otevřete položku, klepněte na **…** a zvolte **Vytisknout štítek**. Přejetím
po řádku s formáty vyberte jeden štítek na stránku, A4 (21 štítků) nebo
Letter (30 štítků). Pokud jste část archu už použili, klepněte na **Vynechat
štítky** jednou za každý použitý štítek. Zkontrolujte QR kód v náhledu
a klepněte na **Tisk** nebo **Sdílet**.

![Náhled archu A4 s jedním QR kódem na iPhonu](../../../assets/screenshots/ios-labels.png)

Pro jednu položku zvolte ve stejné nabídce **Přehled k tisku**. Pro celý
inventář otevřete **Nastavení → Přehledy → Přehled pro pojištění k tisku**.
Chcete-li v PDF větší snímky, zapněte **Velké fotky**. Při otočení zařízení
zůstanou zvolené možnosti zachované.

VoiceOver oznámí název náhledu PDF. Pokud chcete procházet obsah dokumentu,
otevřete ho pomocí tlačítka **Sdílet** ve čtečce PDF.

## Zámek aplikace {#app-lock}

Otevřete **Nastavení → Zámek aplikace → Nastavit PIN**. Zadejte čtyři až osm
číslic, klepněte na **Pokračovat** a PIN zopakujte. Zvolte, za jak dlouho po
opuštění se má aplikace zamknout. Můžete zapnout i Face ID nebo Touch ID.
Po změně uložených tváří nebo otisků prstů zadejte PIN a funkci znovu zapněte.

Přes **Zapomenutý PIN?** se můžete odhlásit a odstranit PIN. Tím ze zařízení
odstraníte i neuložené úpravy, soubory čekající na nahrání a stažené soubory.
Inventář na serveru zůstane.

## Nahrávání na pozadí {#uploads-in-the-background}

Když připojujete soubory, aplikace si po dobu čekání ponechá místní kopii.
Pokud jí systém dá čas na pozadí, můžete zařízení zamknout nebo přejít do
jiné aplikace. Systém zobrazuje průběh a umožňuje nahrávání zastavit.
Pokud ho zastavíte nebo vyprší přidělený čas, klepněte na **Zkusit znovu**.
Pokud se aplikace zavře, znovu ji otevřete a odemkněte, aby nahrávání
pokračovalo. Po vypršení přihlášení čekají soubory na stejný účet. Pokud je
chcete zachovat, přepnutí na jiný účet zrušte.

## Změna serveru a potíže s připojením {#change-servers-or-fix-a-connection}

Počkejte na dokončení nahrávání a uložte úpravy. V **Nastavení** klepněte na
**Server** nebo na přihlašovací obrazovce na **Změnit server**. Před potvrzením
zkontrolujte novou adresu. Změna vás odhlásí a ze zařízení odstraní zámek
aplikace, neuložené úpravy i soubory čekající na nahrání.

| Hlášení | Co zkontrolovat |
| --- | --- |
| Zadejte adresu HTTPS serveru nebo API Inventaria. | Zadejte adresu serveru s HTTPS bez odkazu na sdílení a bez parametrů dotazu. |
| Aplikace nesmí používat místní síť, ve které je tento server. Povolte přístup k místní síti v Nastavení. | Klepněte na **Otevřít nastavení**, povolte aplikaci Inventario přístup k místní síti a vraťte se do ní. Připojení se znovu ověří. |
| Server není dostupný. Zkontrolujte připojení a zkuste to znovu. | Zkontrolujte název serveru, port a síť. Vyžaduje-li server VPN, připojte se k ní. |
| Certifikát serveru se nepodařilo ověřit. Zkontrolujte adresu a certifikát. | Zkontrolujte, že certifikát platí pro název serveru. U soukromé certifikační autority se zeptejte provozovatele, jak ji ověřit a nastavit jako důvěryhodnou. |
| Server vrátil neočekávanou odpověď. Ověřte, zda jde o server Inventaria. | Zkontrolujte cestu. Pokud vás proxy přesměruje na přihlašovací stránku, požádejte provozovatele o přímou adresu serveru. |
| Na serveru nastala chyba. Zkuste to později. | Pokud chyba trvá, požádejte provozovatele o kontrolu serveru. |
| Platnost přihlášení skončila. Přihlaste se znovu. | Pro nahrání čekajících souborů použijte stejný účet. |

## Na iPadu {#on-ipad}

Na každé stránce je vlevo nahoře název otevřeného inventáře a vpravo nahoře
vaše fotka. Položky, místa a soubory se zobrazují jako velké dlaždice: tři
v řadě, když držíte iPad na výšku, a čtyři, když ho otočíte. V úzkém okně Split
View vypadá aplikace jako na iPhonu.

Otevřená položka vyplní celé okno. Zavřete ji křížkem vpravo nahoře nebo
klávesou Escape. Tlačítka pro úpravu a přidání fotek jsou vlevo nahoře.

Pokud chcete více položek přesunout nebo označit štítkem, jednu podržte, zvolte
**Vybrat více** a klepněte na ostatní.

![Dvě vybrané položky a panel nástrojů pro hromadné akce na iPadu](../../../assets/screenshots/ios-ipad-items.png)

Na klávesnici použijte Command-F pro vyhledávání, Command-N pro přidání položky,
Command-R pro opětovné načtení a Command-čárka pro **Nastavení**. Command-1
až Command-5 postupně otevřou karty **Položky**, **Místa**, **Aktivita**,
**Soubory** a **Doručené**. Šipkami se přesouvejte, klávesou Return otevřete
položku a klávesou Escape zavřete okno nebo ukončíte výběr. Před přesunutím
vybraných položek do koše klávesou Delete se aplikace zeptá na potvrzení.

## Soukromí {#privacy}

Aplikace neobsahuje analytický ani reklamní kód. Přihlašovací údaje a změny
v inventáři posílá na server, který si vyberete. Při rozpoznávání dostane fotky
tento server a předá je nastavenému poskytovateli. Při přihlášení přes
poskytovatele zadejte jeho přihlašovací údaje v jeho okně.

Klíčenka zařízení uchovává adresu serveru a relaci. Aplikace si pro každý účet
zvlášť ukládá poslední inventář, otevřené stránky, místní úpravy, soubory
v mezipaměti a soubory čekající na nahrání. Tyto složky se nezálohují.
Po připojení k záznamu opustí nahrané soubory frontu. Kopie v mezipaměti může
systém odstranit dřív. Odhlášení, změna serveru nebo přepnutí účtu odstraní
místní soubory předchozího účtu. Při pouhém vypršení přihlášení zůstanou do
dalšího přihlášení. Kopie uložené mimo aplikaci zůstanou tam, kam jste je uložili.

Chcete-li na serveru smazat svůj účet, otevřete **Nastavení → Smazat účet**.
Nejdřív si uložte kopii dat. Pokud vás aplikace vyzve, zadejte heslo a klepněte
na **Smazat můj účet**. Tím trvale smažete účet a každý inventář, ve kterém
jste jediným členem. Ve sdílených inventářích možná budete muset nejdřív
převést vlastnictví.
