// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// Time-zone display names after `registerTimeZoneNames()` (D-JDK-14), against Temurin 21.0.13: the zone strings and
/// `DateFormatSymbols.hashCode()` (which hashes them) on a runtime without jdk.localedata (`--limit-modules
/// java.base`) and, with the complete locale set registered, on the full runtime.
module flint.java.util.internal.locale.zone_names_test;

import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.locale.timezones : registerTimeZoneNames;
import flint.java.text.dateformatsymbols : DateFormatSymbols;
import flint.java.util.internal.locale.zonenames : registerZoneNames;
import flint.java.util.locale : Locale;
import flint.java.util.internal.locale.golden_support : withAllLocales;
import std.exception : collectException;

@safe:

private int hashOf(string tag)
{
    return DateFormatSymbols.getInstance(Locale.forLanguageTag(tag)).hashCode();
}

private string[][] zonesOf(string tag)
{
    return DateFormatSymbols.getInstance(Locale.forLanguageTag(tag)).getZoneStrings();
}

@("Time-zone names: java.base's tables for every locale once registered")
unittest
{
    assert(collectException!UnsupportedOperationException(zonesOf("en")) !is null); // opt-in
    registerTimeZoneNames();
    scope (exit)
        registerZoneNames(null);
    auto en = zonesOf("en");
    assert(en.length == 602 && en[0] == [
        "America/Los_Angeles", "Pacific Standard Time", "PST", "Pacific Daylight Time", "PDT",
        "Pacific Time", "PT"
    ]);
    assert(zonesOf("und").length == 587 && zonesOf("und")[0][1] == "Coordinated Universal Time");
    foreach (tag; ["en", "en-US", "en-GB", "hi-Latn"])
        assert(hashOf(tag) == 449_653_653, tag);
    foreach (tag; ["und", "fr", "de-CH"])
        assert(hashOf(tag) == -799_332_314, tag);
    // nn: Java gives it the COMPAT adapter, whose JRE names have 597 rows.
    assert(zonesOf("nn").length == 597 && hashOf("nn") == -1_085_458_077);
    assert(DateFormatSymbols.getInstance(Locale.US).equals(DateFormatSymbols.getInstance(Locale.UK)));
    en[0][0] = "changed";
    assert(zonesOf("en")[0][0] == "America/Los_Angeles");
}

@("Time-zone names: with locale data registered, only the locales whose names are these tables")
unittest
{
    registerTimeZoneNames();
    scope (exit)
        registerZoneNames(null);
    withAllLocales(() {
        assert(hashOf("en") == 449_653_653 && hashOf("en-US") == 449_653_653);
        assert(hashOf("und") == -799_332_314);
        // en-GB's names on the full runtime are its own (Temurin: hashCode 1972752572); Flint doesn't keep them.
        assert(collectException!UnsupportedOperationException(zonesOf("en-GB")) !is null);
        assert(!DateFormatSymbols.getInstance(Locale.US).equals(DateFormatSymbols.getInstance(Locale.UK)));
    });
}
