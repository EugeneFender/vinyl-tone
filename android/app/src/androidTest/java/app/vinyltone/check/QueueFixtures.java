package app.vinyltone.check;

import android.content.*;
import android.database.*;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;

/** Only static test rows. No paths or user files are exposed. */
public final class QueueFixtures extends ContentProvider {
    public boolean onCreate() { return true; }
    public String getType(Uri uri) { return null; }
    public int update(Uri uri, ContentValues v, String s, String[] args) { return 0; }
    public int delete(Uri uri, String s, String[] args) { return 0; }
    public Uri insert(Uri uri, ContentValues v) { return null; }

    public Cursor query(Uri uri, String[] fields, String where, String[] args, String order) {
        MatrixCursor rows = new MatrixCursor(new String[]{Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE});
        switch (DocumentsContract.getDocumentId(uri)) {
            case "root":
                rows.addRow(new Object[]{"album","Album",Document.MIME_TYPE_DIR});
                rows.addRow(new Object[]{"art","cover.jpg","image/jpeg"});
                rows.addRow(new Object[]{"mix","Mix.m3u","audio/x-mpegurl"});
                break;
            case "album":
                rows.addRow(new Object[]{"ten","10.wav","audio/wav"});
                rows.addRow(new Object[]{"two","2.wav","audio/wav"});
                break;
        }
        return rows;
    }
}
