package br.varanda.servidor;

import static br.varanda.servidor.Nativo.com;
import static br.varanda.servidor.Nativo.texto;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/** Avisa quando há versão nova no GitHub. Não baixa nem instala nada sozinho. */
final class Atualizacao {
    interface Resposta {
        void dizer(String texto);
    }

    private static final String ENDERECO = "https://api.github.com/repos/JP-Redes/varanda-roku/releases/latest";
    private static final String ARQUIVO = "https://github.com/JP-Redes/varanda-roku/releases/latest/download/varanda-servidor.apk";
    private static final long HORA = 3600_000L;
    private static long procurada;

    private Atualizacao() {}

    /** Ao abrir o app, no máximo a cada 12 horas. */
    static void procurarSozinho(Activity tela) {
        if (procurada == 0 || System.currentTimeMillis() - procurada > 12 * HORA) procurar(tela, null);
    }

    /** Com {@code resposta}, a pessoa pediu: mostra mesmo a versão adiada ou ignorada. */
    static void procurar(Activity tela, Resposta resposta) {
        procurada = System.currentTimeMillis();
        new Thread(() -> {
            String texto = baixar();
            String novidade = texto == null ? null : Nativo.novidade(texto);
            tela.runOnUiThread(() -> {
                if (tela.isFinishing() || tela.isDestroyed()) return;
                if (resposta != null) resposta.dizer(texto == null ? texto("Sem resposta agora. Tente mais tarde.") : novidade == null ? texto("Você já tem a versão mais nova.") : "");
                if (novidade != null) mostrar(tela, novidade, resposta != null);
            });
        }).start();
    }

    private static void mostrar(Activity tela, String novidade, boolean pedido) {
        int fim = novidade.indexOf('\n');
        String versao = novidade.substring(0, fim);
        SharedPreferences escolhas = tela.getSharedPreferences("atualizacao", Context.MODE_PRIVATE);
        boolean calada = versao.equals(escolhas.getString("ignorar", "")) || System.currentTimeMillis() < escolhas.getLong("adiar", 0);
        if (calada && !pedido) return;
        new AlertDialog.Builder(tela)
            .setTitle(com(texto("Versão {} disponível"), versao))
            .setMessage(novidade.substring(fim + 1))
            .setPositiveButton(texto("Baixar"), (d, b) -> {
                try {
                    tela.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(ARQUIVO)));
                } catch (ActivityNotFoundException semNavegador) {
                    new AlertDialog.Builder(tela).setMessage(texto("Este aparelho não tem navegador. Baixe em github.com/JP-Redes/varanda-roku.")).setPositiveButton(texto("Entendi"), null).show();
                }
            })
            .setNegativeButton(texto("Lembrar depois"), (d, b) -> escolhas.edit().putLong("adiar", System.currentTimeMillis() + 72 * HORA).apply())
            .setNeutralButton(texto("Ignorar"), (d, b) -> escolhas.edit().putString("ignorar", versao).apply())
            .show();
    }

    private static String baixar() {
        HttpURLConnection conexao = null;
        try {
            conexao = (HttpURLConnection) new URL(ENDERECO).openConnection();
            conexao.setConnectTimeout(8000);
            conexao.setReadTimeout(8000);
            conexao.setRequestProperty("User-Agent", "varanda-servidor");
            if (conexao.getResponseCode() != 200) return null;
            ByteArrayOutputStream tudo = new ByteArrayOutputStream();
            try (InputStream entrada = conexao.getInputStream()) {
                byte[] parte = new byte[16384];
                for (int n; (n = entrada.read(parte)) > 0; ) {
                    tudo.write(parte, 0, n);
                    if (tudo.size() > 2 << 20) return null;
                }
            }
            return tudo.toString("UTF-8");
        } catch (IOException semRede) {
            return null;
        } finally {
            if (conexao != null) conexao.disconnect();
        }
    }
}
