package com.typewritermc.playtest.launch;

/**
 * The heap each kind of game JVM may take, declared once. Each cap is the heap its kind ran the
 * playtest suite with on the 16 GB CI runner, so every part of the game fits on it at once.
 */
public enum PartLimit {
    /** The Paper every attempt runs on. */
    PAPER(2576),
    /** One warm client. */
    CLIENT(745),
    /** The pool. */
    POOL(324);

    /** The heap the JVM may take, in MiB. */
    public final int heapMib;

    PartLimit(int heapMib) {
        this.heapMib = heapMib;
    }

    /** The JVM flag that caps a heap at this kind's size. */
    public String heapFlag() {
        return "-Xmx" + heapMib + "m";
    }
}
