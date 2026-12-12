package com.typewritermc.playtest.client;

import java.util.ArrayList;
import java.util.List;

/**
 * The numbering of the client's records and the markers they answer. Records are numbered from 1 by a
 * sequence that only grows, and a change the client handles now first shows in the record numbered
 * {@link #next()}. Paper sends a marker on the game connection behind every packet it sent before, and the
 * client handles it in order with them: the record the next drawn frame sends, changed or not, shows all
 * of those packets, and its number answers the marker. Render thread only.
 */
final class Records {
    /** The record a drawn frame sends, numbered {@code sequence}, and the requests whose markers it answers. */
    record Sent(long sequence, List<Long> answers) {}

    private final List<Long> markers = new ArrayList<>();
    private long sent;
    private boolean forced;

    /** The number of the last record sent, 0 before the first. */
    long sent() {
        return sent;
    }

    /** The number the next record gets: a change handled now first shows in it. */
    long next() {
        return sent + 1;
    }

    /** The next drawn frame sends its record, changed or not. */
    void force() {
        forced = true;
    }

    /** Paper's marker for request {@code request} arrived: the next drawn frame's record answers it. */
    void marked(long request) {
        markers.add(request);
    }

    /**
     * A drawn frame ended, its record {@code changed} from the last one sent or not: the record goes out
     * when it changed, is forced or answers a marker, and answers every marker that arrived before it.
     * Returns it, or null when no record goes out.
     */
    Sent frameEnded(boolean changed) {
        if (!changed && !forced && markers.isEmpty()) return null;
        forced = false;
        var record = new Sent(++sent, List.copyOf(markers));
        markers.clear();
        return record;
    }
}
