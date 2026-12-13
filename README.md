# AO3 Reader

Aplikacja na iOS do czytania utworów z [Archive of Our Own](https://archiveofourown.org/).
Nie wymaga konta: biblioteka, kolejka „do przeczytania”, obserwowanie nowych rozdziałów
i historia działają lokalnie na telefonie. Logowanie jest opcjonalne i daje jedynie dostęp
do utworów, które autorzy udostępnili tylko zalogowanym.

## Funkcje (etap 1)

- **Wyszukiwanie** z filtrami (fandom, relacje, postacie, tagi, wykluczone tagi, ocena, stan,
  długość, język, sortowanie) oraz przeglądanie utworów po tagu.
- **Lokalna biblioteka** zamiast funkcji konta AO3: statusy *Czytam / Do przeczytania /
  Przeczytane / Porzucone*, własne półki, notatki, historia czytania, postęp w rozdziale.
  Gesty: przesunięcie w prawo – „na później”, w lewo – „przeczytane”.
- **Ukrywanie** utworów z wybranymi tagami i (opcjonalnie) już przeczytanych.
- **Obserwowanie** utworów w trakcie pisania: sprawdzanie nowych rozdziałów ręcznie i w tle,
  powiadomienia, licznik na zakładce *Nowości*.
- **Czytnik** w aplikacji: rozmiar czcionki, krój, interlinia, marginesy, justowanie,
  motywy (jasny, sepia, ciemny, czarny), zapamiętywanie miejsca, notatki autora.
- **Offline**: zapis całego utworu albo wybranych rozdziałów.
- **EPUB i Kindle**: EPUB 3 z wybranego zakresu rozdziałów (strona tytułowa z tagami i
  streszczeniem, spis treści), wysyłany e-mailem na adres Send to Kindle albo udostępniany
  przez arkusz udostępniania (aplikacja Kindle, Książki, Pliki…). Aplikacja pamięta, które
  rozdziały już wysłano, i podpowiada zakres „niewysłane”.

## Budowa projektu

```
Package.swift          pakiet AO3Kit (wspólny kod, testowany także na Linuksie)
Sources/AO3Kit/        klient AO3, parser HTML, EPUB, biblioteka, magazyn offline
Sources/ao3-cli/       narzędzie wiersza poleceń do testów
Tests/AO3KitTests/     testy jednostkowe (wzorcowe strony HTML z fikcyjną treścią)
App/project.yml        definicja projektu Xcode (XcodeGen)
App/AO3Reader/         aplikacja SwiftUI (iOS 17+)
```

### Uruchomienie aplikacji

Wymagany Mac z Xcode 16 lub nowszym.

```sh
brew install xcodegen
cd App
xcodegen generate
open AO3Reader.xcodeproj
```

W Xcode: *Signing & Capabilities* → wybierz swój zespół (wystarczy darmowe konto Apple ID)
i zmień `PRODUCT_BUNDLE_IDENTIFIER` na własny, np. `pl.twojanazwa.AO3Reader`. Następnie
uruchom na telefonie podłączonym kablem.

### Kindle – konfiguracja jednorazowa

1. Na amazon.com → *Treści i urządzenia* → *Preferencje* → *Ustawienia dokumentów osobistych*
   odczytaj adres Send to Kindle (…@kindle.com).
2. W tym samym miejscu dodaj do *Zatwierdzonej listy e-mail* adres, z którego wysyła
   aplikacja Mail na iPhonie.
3. W aplikacji: *Ustawienia* → *Kindle* → wpisz adres …@kindle.com.

Wysyłka korzysta z aplikacji Mail (iOS nie pozwala wysłać e-maila bez potwierdzenia
użytkownika). Bez skonfigurowanej Poczty można użyć „Udostępnij EPUB” i wybrać aplikację Kindle.

### Pakiet i narzędzie wiersza poleceń

```sh
swift test
swift run ao3-cli search "coffee shop"
swift run ao3-cli info 2080878
swift run ao3-cli epub 10057010 --chapters 3-7 -o ~/Desktop
```

## Zasady korzystania z AO3

- AO3 nie ma publicznego API; aplikacja czyta publiczne strony, jak przeglądarka.
- Zapytania są ograniczone do jednego na 3 sekundy; po odpowiedzi „429 Too Many Requests”
  aplikacja czeka zgodnie z nagłówkiem `Retry-After`. Cały utwór pobierany jest jednym
  zapytaniem (`view_full_work`), także gdy wybrano tylko część rozdziałów.
- Utwory udostępnione przez autorów tylko zalogowanym są bez konta pokazywane jako
  niedostępne – aplikacja nie obchodzi tego ograniczenia.
- Pobrane teksty służą do prywatnego czytania; prawa do nich mają autorzy.
