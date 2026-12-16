import app.vinyltone.lab.Playlist;
import app.vinyltone.lab.QueuePosition;
import java.util.*;
import java.io.*;
import java.nio.charset.StandardCharsets;

public class PlaylistTest {
    static List<String> read(String text) throws IOException {
        return Playlist.read(new ByteArrayInputStream(text.getBytes(StandardCharsets.UTF_8)));
    }
    public static void main(String[] args) throws IOException {
        assert read("\uFEFF#EXTM3U\r\n#EXTINF:30,Name\n2.mp3\n1.mp3\n2.mp3").equals(List.of("2.mp3","1.mp3","2.mp3"));
        assert read("[playlist]\nFile10=十.mp3\nTitle1=A\nFile2=Два.flac").equals(List.of("Два.flac","十.mp3"));
        assert Playlist.resolve("Mix","..\\Album\\01.wav").equals("Album/01.wav");
        assert Playlist.resolve("","../song.mp3")==null;
        assert Playlist.resolve("","https://example.org/a")==null;
        assert Playlist.resolve("","/private/song.mp3")==null;
        var songs=new ArrayList<>(List.of("10.wav","02.wav","1.wav"));
        songs.sort(Playlist::compare);
        assert songs.equals(List.of("1.wav","02.wav","10.wav"));
        QueuePosition queue=new QueuePosition();
        queue.reset(3);
        var first=queue.current();
        queue.move(-1);
        assert first==queue.current();
        queue.move(1);
        queue.finished(first);
        assert queue.current().index==1;
        queue.move(-1);
        queue.finished(first);
        assert queue.current().index==0;
        queue.finished(queue.current());
        assert queue.current().index==1;
        queue.select(2);
        queue.move(1);
        assert queue.current().index==2;
        queue.finished(queue.current());
        assert queue.current().index==3;
        queue.reset(1);
        assert queue.current().index==0;
        System.out.println("Playlist and queue tests passed");
    }
}
