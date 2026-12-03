// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The complete locale data set: every CLDR bundle Temurin 21.0.13+9 has for numbers and currency symbols, root and
English for dates and names, and the COMPAT adapter's bundles. Linking it is the application's choice (D-JDK-12:
locale data is opt-in at composition): its composition root calls `registerAllLocales()` once, before any
locale-sensitive work, and only then are these tables part of the program. Without it the engine answers as a
Java runtime without the jdk.localedata module does, from the root and English data in java.base. An application
that serves a few languages registers their families from `flint.java.locale.languages` instead, and links only
those.

---
import flint.java.locale.all : registerAllLocales;

int main()
{
    registerAllLocales();
    // ... compose and run the application
    return 0;
}
---
+/
module flint.java.locale.all;

import flint.java.util.internal.locale.data.layout : LocaleTables;

@safe:

/// The complete set's tables.
immutable LocaleTables allLocales = LocaleTables(&index.index, &numbers.store, &dates.store,
        &currencysymbols.store, &currencynames.store, &localenames.store, &jrenumbers.store,
        &jredates.store, &jrecurrencysymbols.store, &jrecurrencynames.store,
        &jrelocalenames.store, &cldrtags.tags, &jreformattags.tags, &jrecurrencytags.tags,
        &jrelocalenametags.tags, null, &available.available, &jrecollation.store, &jrecollationtags.tags,
        collationtexts.texts[]);

/// Make the complete set the locale engine's data, for every locale-sensitive JDK type.
void registerAllLocales() nothrow
{
    import flint.java.util.internal.locale.provider : completeResolver, registerLocaleTables;

    registerLocaleTables(&allLocales, &completeResolver);
}

private:

import index = flint.java.util.internal.locale.data.index;
import numbers = flint.java.util.internal.locale.data.numbers;
import dates = flint.java.util.internal.locale.data.dates;
import currencysymbols = flint.java.util.internal.locale.data.currencysymbols;
import currencynames = flint.java.util.internal.locale.data.currencynames;
import localenames = flint.java.util.internal.locale.data.localenames;
import jrenumbers = flint.java.util.internal.locale.data.jrenumbers;
import jredates = flint.java.util.internal.locale.data.jredates;
import jrecurrencysymbols = flint.java.util.internal.locale.data.jrecurrencysymbols;
import jrecurrencynames = flint.java.util.internal.locale.data.jrecurrencynames;
import jrelocalenames = flint.java.util.internal.locale.data.jrelocalenames;
import cldrtags = flint.java.util.internal.locale.data.cldrtags;
import jreformattags = flint.java.util.internal.locale.data.jreformattags;
import jrecurrencytags = flint.java.util.internal.locale.data.jrecurrencytags;
import jrelocalenametags = flint.java.util.internal.locale.data.jrelocalenametags;
import available = flint.java.util.internal.locale.data.available;
import jrecollation = flint.java.util.internal.locale.data.jrecollation;
import jrecollationtags = flint.java.util.internal.locale.data.jrecollationtags;
import collationtexts = flint.java.util.internal.locale.data.collationtexts;
