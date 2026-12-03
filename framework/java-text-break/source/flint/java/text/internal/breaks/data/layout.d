// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// The layout of the rule-based break iterator tables (tools/GenBreakData.java).
module flint.java.text.internal.breaks.data.layout;

@safe:

/// One break iterator's tables, decoded from Java's BIdata file as `RuleBasedBreakIterator.setupTables` reads it.
struct BreakRules
{
    immutable(short)[] stateTable; /// Forward transitions: state * categories + category.
    immutable(short)[] backwardsStateTable; /// Backward transitions.
    immutable(bool)[] endStates; /// Per state: a break follows.
    immutable(bool)[] lookaheadStates; /// Per state: a lookahead state.
    immutable(ushort)[] bmpIndices; /// `CompactByteArray` indexes, one per 128 BMP characters.
    immutable(byte)[] bmpData; /// `CompactByteArray` values: the category of each BMP character (-1 ignores it).
    immutable(int)[] supplementary; /// `SupplementaryCharacterData`: `first code point << 8 | category` runs.
    long checksum; /// The data file's checksum (`hashCode` and `equals`).
}
