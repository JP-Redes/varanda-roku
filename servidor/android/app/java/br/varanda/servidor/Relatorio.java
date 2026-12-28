package br.varanda.servidor;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;

/** Entrega o relatório ao app que a pessoa escolheu para compartilhar. Só existe um arquivo aqui. */
public final class Relatorio extends ContentProvider {
    static final String NOME = "varanda-relatorio.txt";
    static final Uri ENDERECO = Uri.parse("content://br.varanda.servidor.relatorio/" + NOME);

    private static File arquivo(Context onde) {
        return new File(onde.getCacheDir(), NOME);
    }

    static void escrever(Context onde, String texto) throws IOException {
        try (FileOutputStream saida = new FileOutputStream(arquivo(onde))) {
            saida.write(texto.getBytes("UTF-8"));
        }
    }

    @Override
    public ParcelFileDescriptor openFile(Uri endereco, String modo) throws FileNotFoundException {
        if (!ENDERECO.equals(endereco) || !"r".equals(modo)) throw new FileNotFoundException();
        return ParcelFileDescriptor.open(arquivo(getContext()), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri endereco, String[] colunas, String filtro, String[] valores, String ordem) {
        if (colunas == null) colunas = new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        MatrixCursor resposta = new MatrixCursor(colunas);
        MatrixCursor.RowBuilder linha = resposta.newRow();
        for (String coluna : colunas) {
            if (OpenableColumns.DISPLAY_NAME.equals(coluna)) linha.add(NOME);
            else if (OpenableColumns.SIZE.equals(coluna)) linha.add(arquivo(getContext()).length());
            else linha.add(null);
        }
        return resposta;
    }

    @Override
    public String getType(Uri endereco) {
        return "text/plain";
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Uri insert(Uri endereco, ContentValues valores) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int update(Uri endereco, ContentValues valores, String filtro, String[] argumentos) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int delete(Uri endereco, String filtro, String[] argumentos) {
        throw new UnsupportedOperationException();
    }
}
