package app.vinyltone.lab;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.regex.*;

/** Playlist paths are keys into the selected tree, never URIs to open directly. */
public final class Playlist {
    static final Pattern ITEM = Pattern.compile("(?i)^File(\\d{1,8})\\s*=\\s*(.+)$");
    private static final int LIMIT = 4 * 1024 * 1024;
    public static List<String> read(InputStream stream) throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        byte[] chunk = new byte[8192];
        for (int n; (n = stream.read(chunk)) >= 0;) {
            if (bytes.size() + n > LIMIT) throw new IOException("Playlist too large");
            bytes.write(chunk, 0, n);
        }
        String text = new String(bytes.toByteArray(), StandardCharsets.UTF_8);
        if (text.startsWith("\uFEFF")) text = text.substring(1);
        boolean pls = text.trim().toLowerCase(Locale.ROOT).startsWith("[playlist]");
        List<String> lines = new ArrayList<>();
        TreeMap<Integer,String> ordered = new TreeMap<>();
        try (BufferedReader reader = new BufferedReader(new StringReader(text))) {
            for (String line; (line = reader.readLine()) != null;) {
                line = line.trim();
                if (line.isEmpty() || line.startsWith("#")) continue;
                if (pls) {
                    Matcher m = ITEM.matcher(line);
                    if (m.matches()) ordered.put(Integer.parseInt(m.group(1)), m.group(2));
                } else lines.add(line);
                if (lines.size() + ordered.size() > 50000) throw new IOException("Too many entries");
            }
        }
        if (pls) lines.addAll(ordered.values());
        return lines;
    }

    public static String resolve(String base, String entry) {
        String path = entry.replace('\\','/');
        if (path.startsWith("/") || path.contains(":")) return null;
        Deque<String> parts = new ArrayDeque<>();
        for (String part : (base + "/" + path).split("/")) {
            if (part.equals(".") || part.isEmpty()) continue;
            if (part.equals("..")) {
                if (parts.isEmpty()) return null;
                parts.removeLast();
            } else parts.add(part);
        }
        return String.join("/", parts);
    }

    // Compare digit runs without converting long track numbers to integers.
    public static int compare(String a, String b) {
        int i=0, j=0;
        while (i<a.length() && j<b.length()) {
            char c=a.charAt(i), d=b.charAt(j);
            if (Character.isDigit(c) && Character.isDigit(d)) {
                int u=i, v=j;
                while (i<a.length() && Character.isDigit(a.charAt(i))) i++;
                while (j<b.length() && Character.isDigit(b.charAt(j))) j++;
                while (u<i-1 && a.charAt(u)=='0') u++;
                while (v<j-1 && b.charAt(v)=='0') v++;
                int diff=Integer.compare(i-u,j-v);
                if (diff==0) diff=a.substring(u,i).compareTo(b.substring(v,j));
                if (diff!=0) return diff;
            } else {
                int diff=Character.compare(Character.toLowerCase(c),Character.toLowerCase(d));
                if (diff!=0) return diff;
                i++; j++;
            }
        }
        int diff=Integer.compare(a.length()-i,b.length()-j);
        return diff!=0 ? diff : a.compareTo(b);
    }
}
