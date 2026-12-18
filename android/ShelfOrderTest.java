import app.vinyltone.lab.Record;
import app.vinyltone.lab.ShelfEntry;
import java.io.File;
import java.util.List;

class ShelfOrderTest {
    static ShelfEntry item(String album, String artist, String year, int plays) {
        var record = new Record(new File(album), album, List.of(), List.of(180.));
        return new ShelfEntry(record,album,artist,year,plays,0.0);
    }
    public static void main(String[] args) {
        var first = item("A","Artist","1999",12);
        var second = item("B","ARTIST","2001",2);
        var other = item("C","","",0);
        var albums = List.of(other,first,second);
        var groups = ShelfEntry.Companion.rows(albums,"shelfArtist","shelfYear",true,"open",key->key);
        var actions = groups.getSecond();
        assert groups.getFirst().size()==7;
        assert actions.size()==3 && !actions.containsKey(2) && !actions.containsKey(5);
        assert actions.get(3)==second.getRecord() && actions.get(4)==first.getRecord();
        assert actions.get(6)==other.getRecord();
        var flat = ShelfEntry.Companion.rows(albums,"shelfNone","shelfPlays",true,"open",key->key);
        assert flat.getSecond().get(2)==first.getRecord();
        assert flat.getSecond().get(4)==other.getRecord();
        assert first.field("shelfDecade").equals("1990–1999");
        System.out.println("Grouped headers, actions, year, decade and plays passed");
    }
}
