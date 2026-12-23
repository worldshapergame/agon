// platform/android/java/AgonFiles.java (WS1): shows Agon's folder in the Files app of the phone, so that
// players can copy worlds, mods and packs in and out, and gives single files to other apps when the player shares them.
package com.brainiac.agon;

import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.provider.DocumentsContract.Root;
import android.provider.DocumentsProvider;
import android.webkit.MimeTypeMap;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

public class AgonFiles extends DocumentsProvider {
    private static final String AUTHORITY = "com.brainiac.agon.files";
    private static final String TOP = "agon:";                   // the id of a file is TOP and its path inside the folder
    private static final String[] ROOT = { Root.COLUMN_ROOT_ID, Root.COLUMN_DOCUMENT_ID, Root.COLUMN_TITLE, Root.COLUMN_ICON, Root.COLUMN_FLAGS };
    private static final String[] FILE = { Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE,
            Document.COLUMN_LAST_MODIFIED, Document.COLUMN_FLAGS };

    private File top;                                            // Agon's folder. Android has several names for it: always the real one

    static Uri address(String name) {                            // of a file, by its name inside the folder
        return DocumentsContract.buildDocumentUri(AUTHORITY, TOP + name);
    }

    private File file(String id) throws FileNotFoundException {  // never outside Agon's folder
        try {
            File file = new File(top, id.substring(TOP.length())).getCanonicalFile();
            if (id.startsWith(TOP) && (file.equals(top) || file.getPath().startsWith(top.getPath() + "/"))) return file;
        } catch (IOException | RuntimeException e) {
            // the same answer as below
        }
        throw new FileNotFoundException(id);
    }

    private static boolean hidden(String name) {                 // what the game makes again by itself
        return name.equals("cache") || name.startsWith(".") || name.endsWith(".part");
    }

    private static String type(File file) {
        if (file.isDirectory()) return Document.MIME_TYPE_DIR;
        String name = file.getName();
        if (name.endsWith(".agon") || name.endsWith(".agonmod") || name.endsWith(".agonpack")) return "application/x-agon";
        String known = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(name.lastIndexOf('.') + 1).toLowerCase());
        return known != null ? known : "application/octet-stream";
    }

    private void add(MatrixCursor to, String id, File file) {
        boolean top = id.equals(TOP);
        int can = file.isDirectory() ? Document.FLAG_DIR_SUPPORTS_CREATE : Document.FLAG_SUPPORTS_WRITE;
        if (!top) can |= Document.FLAG_SUPPORTS_DELETE | Document.FLAG_SUPPORTS_RENAME;
        to.newRow().add(Document.COLUMN_DOCUMENT_ID, id).add(Document.COLUMN_DISPLAY_NAME, top ? "Agon" : file.getName())
                .add(Document.COLUMN_MIME_TYPE, type(file)).add(Document.COLUMN_SIZE, file.length())
                .add(Document.COLUMN_LAST_MODIFIED, file.lastModified()).add(Document.COLUMN_FLAGS, can);
    }

    private void changed(File folder) {
        String path = folder.equals(top) ? "" : folder.getPath().substring(top.getPath().length() + 1);
        getContext().getContentResolver().notifyChange(DocumentsContract.buildChildDocumentsUri(AUTHORITY, TOP + path), null);
    }

    @Override
    public boolean onCreate() {
        try {
            top = getContext().getFilesDir().getCanonicalFile();
        } catch (IOException e) {
            top = getContext().getFilesDir();
        }
        return true;
    }

    @Override
    public Cursor queryRoots(String[] columns) {
        MatrixCursor out = new MatrixCursor(columns != null ? columns : ROOT);
        out.newRow().add(Root.COLUMN_ROOT_ID, "agon").add(Root.COLUMN_DOCUMENT_ID, TOP).add(Root.COLUMN_TITLE, "Agon")
                .add(Root.COLUMN_ICON, R.mipmap.icon).add(Root.COLUMN_FLAGS, Root.FLAG_LOCAL_ONLY | Root.FLAG_SUPPORTS_CREATE | Root.FLAG_SUPPORTS_IS_CHILD);
        return out;
    }

    @Override
    public Cursor queryDocument(String id, String[] columns) throws FileNotFoundException {
        MatrixCursor out = new MatrixCursor(columns != null ? columns : FILE);
        File file = file(id);
        if (!file.exists()) throw new FileNotFoundException(id);
        add(out, id, file);
        return out;
    }

    @Override
    public Cursor queryChildDocuments(String id, String[] columns, String order) throws FileNotFoundException {
        MatrixCursor out = new MatrixCursor(columns != null ? columns : FILE);
        File[] files = file(id).listFiles();
        for (File file : files != null ? files : new File[0]) {
            if (!hidden(file.getName())) add(out, id.equals(TOP) ? TOP + file.getName() : id + "/" + file.getName(), file);
        }
        out.setNotificationUri(getContext().getContentResolver(), DocumentsContract.buildChildDocumentsUri(AUTHORITY, id));
        return out;
    }

    @Override
    public String getDocumentType(String id) throws FileNotFoundException {
        return type(file(id));
    }

    @Override
    public ParcelFileDescriptor openDocument(String id, String mode, CancellationSignal signal) throws FileNotFoundException {
        return ParcelFileDescriptor.open(file(id), ParcelFileDescriptor.parseMode(mode));
    }

    @Override
    public boolean isChildDocument(String parent, String id) {
        return parent.equals(TOP) ? id.startsWith(TOP) : id.startsWith(parent + "/");
    }

    @Override
    public String createDocument(String parent, String type, String name) throws FileNotFoundException {
        String clean = name.replaceAll("[/\\\\:*?\"<>|\\x00-\\x1f]", "_"), start = parent.equals(TOP) ? TOP : parent + "/", id = start + clean;
        for (int i = 2; file(id).exists(); i++) {                // "dune (2).agon"
            int dot = clean.lastIndexOf('.');
            id = start + (dot > 0 ? clean.substring(0, dot) + " (" + i + ")" + clean.substring(dot) : clean + " (" + i + ")");
        }
        try {
            if (Document.MIME_TYPE_DIR.equals(type) ? file(id).mkdir() : file(id).createNewFile()) {
                changed(file(parent));
                return id;
            }
        } catch (IOException e) {
            // the same answer as below
        }
        throw new FileNotFoundException(id);
    }

    @Override
    public String renameDocument(String id, String name) throws FileNotFoundException {
        File from = file(id);
        int slash = id.lastIndexOf('/');
        String to = (slash < 0 ? TOP : id.substring(0, slash + 1)) + name.replace('/', '_');
        if (id.equals(TOP) || file(to).exists() || !from.renameTo(file(to))) throw new FileNotFoundException(id);
        changed(from.getParentFile());
        return to;
    }

    @Override
    public void deleteDocument(String id) throws FileNotFoundException {
        File file = file(id);
        if (id.equals(TOP) || !delete(file)) throw new FileNotFoundException(id);
        changed(file.getParentFile());
    }

    private static boolean delete(File file) {
        File[] inside = file.listFiles();
        for (File one : inside != null ? inside : new File[0]) delete(one);
        return file.delete();
    }
}
