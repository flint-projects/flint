// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b3;

/** decl-types-positive */
import java.util.List;
import java.util.Map;

public class Holder<T> {
    public int i;
    public long j;
    public boolean z;
    public double d;
    public String s;
    public Integer boxed;
    public Object any;
    public List<String> names;
    public Map<String, Integer> counts;
    public int[][] grid;
    public java.util.Date when;
    public Map.Entry<String, T> entry;
    public T value;
}
