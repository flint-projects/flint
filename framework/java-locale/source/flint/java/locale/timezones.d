// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
Time-zone display names, opt-in at composition (D-JDK-14): Temurin 21.0.13's zone strings for root and English
(CLDR 43; 602 English and 587 root rows of seven names) and the COMPAT adapter's (597 rows), about 50 KB of data. A composition root that formats or lists zone names calls
`registerTimeZoneNames()` once, before any locale-sensitive work; only then are these tables part of the program.
From then on `DateFormatSymbols.getZoneStrings()`, `equals` and `hashCode` answer as Java's for the locales whose
names these are: every locale while the java.base data answers for it (as a runtime without jdk.localedata gives
them), and with locale data registered (`flint.java.locale.all`, `flint.java.locale.languages`) the locales
whose names on Temurin's full runtime are exactly these tables; other locales keep throwing
`UnsupportedOperationException`.

---
import flint.java.locale.timezones : registerTimeZoneNames;

int main()
{
    registerTimeZoneNames();
    // ... compose and run the application
    return 0;
}
---
+/
module flint.java.locale.timezones;

import flint.java.util.internal.locale.zonenames : ZoneNameData;

@safe:

/// The root and English zone names.
immutable ZoneNameData timeZoneNames = ZoneNameData(data.text, data.offsets[], data.english[],
        data.root[], data.jre[], data.baseEnglish[], data.baseJre[], data.completeEnglish[],
        data.completeRoot[], data.completeJre[]);

/// Make Temurin's root and English time-zone names the locale engine's, for `DateFormatSymbols`.
void registerTimeZoneNames() nothrow
{
    import flint.java.util.internal.locale.zonenames : registerZoneNames;

    registerZoneNames(&timeZoneNames);
}

private:

import data = flint.java.util.internal.locale.data.zonenames;
