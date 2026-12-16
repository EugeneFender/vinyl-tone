package app.vinyltone.lab;

/** A playback attempt owns a unique cursor, even after a quick next/previous pair. */
public final class QueuePosition {
    public static final class Entry {
        public final int index;
        private Entry(int index) { this.index=index; }
    }
    private volatile Entry current = new Entry(0);
    private int size;

    public Entry current() { return current; }

    public synchronized void reset(int size) {
        this.size=size;
        current=new Entry(0);
    }
    public synchronized void select(int index) {
        if (index>=0 && index<size && index!=current.index) current=new Entry(index);
    }
    public synchronized void move(int delta) { select(current.index+delta); }

    public synchronized void finished(Entry entry) {
        if (entry==current && entry.index<size) current=new Entry(entry.index+1);
    }
}
