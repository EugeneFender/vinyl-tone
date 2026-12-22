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
        var groups = ShelfEntry.Companion.folders(albums,"shelfArtist");
        assert groups.size()==2 && groups.get(1).getFirst().isEmpty();
        var items=new java.util.ArrayList<>(groups.get(0).getSecond());
        items.sort(ShelfEntry.Companion.comparator("shelfYear",true));
        assert items.equals(List.of(second,first));
        assert groups.get(1).getSecond().equals(List.of(other));
        assert ShelfEntry.Companion.folders(albums,"shelfNone").isEmpty();
        assert ShelfEntry.Companion.folders(albums,"shelfDecade").size()==3;
        assert ShelfEntry.Companion.folders(albums,"shelfType").size()==1;
        assert ShelfEntry.Companion.comparator("shelfPlays",true).compare(first,second)<0;
        System.out.println("Virtual folders and independent album sorting passed");
    }
}
