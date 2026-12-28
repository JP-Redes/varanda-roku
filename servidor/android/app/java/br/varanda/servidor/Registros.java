package br.varanda.servidor;

import static br.varanda.servidor.Nativo.com;
import static br.varanda.servidor.Nativo.texto;

import android.app.Activity;
import android.app.Dialog;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.Uri;
import android.os.Build;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.IOException;
import java.io.OutputStream;
import java.util.Locale;

/** O que o servidor fez, para achar problemas, e o relatório para enviar a quem for ajudar. */
final class Registros {
    static final int SALVAR = 7;
    private static final String CONTATO = "jp.redes@outlook.com.br";
    private static final int FUNDO = 0xFF111318;
    private static final int SUAVE = 0xFFA3A5AB;
    private static boolean pronto;

    private Registros() {}

    /** Liga os registros uma vez, com as falhas do próprio app. */
    static synchronized void preparar(Context onde) {
        // Antes da saída: o idioma do aparelho pode mudar com o app vivo.
        Nativo.idioma(Locale.getDefault().toLanguageTag());
        if (pronto) return;
        pronto = true;
        Nativo.registrar(onde.getFilesDir().getPath(), "Android " + Build.VERSION.RELEASE + " (API " + Build.VERSION.SDK_INT + "), " + Build.MANUFACTURER + " " + Build.MODEL + ", " + Build.SUPPORTED_ABIS[0]);
        Nativo.anotar("App aberto.");
        Thread.UncaughtExceptionHandler antes = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((linha, falha) -> {
            StringBuilder texto = new StringBuilder("O app parou: ").append(falha);
            StackTraceElement[] pilha = falha.getStackTrace();
            for (int i = 0; i < Math.min(4, pilha.length); i++) texto.append(" < ").append(pilha[i].getFileName()).append(':').append(pilha[i].getLineNumber());
            Nativo.anotar(texto.toString());
            if (antes != null) antes.uncaughtException(linha, falha);
        });
    }

    static void mostrar(Activity tela, Typeface texto, Typeface forte, Typeface letreiro) {
        Dialog janela = new Dialog(tela, R.style.Varanda);
        LinearLayout coluna = new LinearLayout(tela);
        coluna.setOrientation(LinearLayout.VERTICAL);
        coluna.setBackgroundColor(FUNDO);
        int borda = dp(tela, 24);
        coluna.setPadding(borda, borda, borda, 0);

        LinearLayout topo = new LinearLayout(tela);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        TextView titulo = escrever(tela, texto("Registros"), 31, letreiro, 0xFFFFFFFF);
        if (Build.VERSION.SDK_INT >= 28) titulo.setAccessibilityHeading(true);
        topo.addView(titulo, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        topo.addView(botao(tela, texto("Voltar"), forte, false, v -> janela.dismiss()));
        coluna.addView(topo);

        TextView nota = escrever(tela, texto("O que o servidor fez, para achar problemas. Não inclui nomes de vídeos nem chaves; os endereços são os da sua rede de casa. Nada é enviado sem você pedir."), 15, texto, SUAVE);
        nota.setPadding(0, dp(tela, 12), 0, dp(tela, 16));
        coluna.addView(nota);

        LinearLayout acoes = new LinearLayout(tela);
        acoes.addView(botao(tela, texto("Enviar por e-mail"), forte, true, v -> enviar(tela)));
        LinearLayout.LayoutParams ao = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        // Em tela estreita ou com letra grande os dois não cabem lado a lado.
        android.content.res.Configuration medidas = tela.getResources().getConfiguration();
        if (medidas.screenWidthDp / medidas.fontScale < 390) {
            acoes.setOrientation(LinearLayout.VERTICAL);
            ao.topMargin = dp(tela, 10);
        } else {
            ao.leftMargin = dp(tela, 10);
        }
        acoes.addView(botao(tela, texto("Exportar relatório"), forte, false, v -> escolherLugar(tela)), ao);
        coluna.addView(acoes);

        StringBuilder linhas = new StringBuilder();
        for (String linha : Nativo.registros().split("\n")) {
            // "2026-12-26 20:07:20 texto": o ano não ajuda aqui.
            linhas.append(linha.length() > 20 ? linha.substring(8, 10) + "/" + linha.substring(5, 7) + linha.substring(10) : linha).append("\n\n");
        }
        TextView lista = escrever(tela, linhas.toString(), 13, texto, 0xFFFFFFFF);
        lista.setTextIsSelectable(true);
        lista.setPadding(0, dp(tela, 20), 0, dp(tela, 24));
        ScrollView rolagem = new ScrollView(tela);
        rolagem.addView(lista);
        coluna.addView(rolagem, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));

        if (Build.VERSION.SDK_INT >= 30) {
            coluna.setOnApplyWindowInsetsListener((v, bordas) -> {
                android.graphics.Insets b = bordas.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                v.setPadding(b.left + borda, b.top + borda, b.right + borda, b.bottom);
                return bordas;
            });
        }
        janela.setContentView(coluna);
        janela.getWindow().setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
        janela.getWindow().setWindowAnimations(android.R.style.Animation_Translucent);
        janela.show();
    }

    private static void enviar(Activity tela) {
        try {
            Relatorio.escrever(tela, Nativo.relatorio());
        } catch (IOException semEspaco) {
            dizer(tela, com(texto("Não foi possível criar o relatório: {}"), semEspaco.getMessage()));
            return;
        }
        Intent envio = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_STREAM, Relatorio.ENDERECO).putExtra(Intent.EXTRA_SUBJECT, texto("Relatório do Varanda Servidor"));
        envio.setClipData(ClipData.newRawUri("", Relatorio.ENDERECO));
        envio.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        envio.putExtra(Intent.EXTRA_EMAIL, new String[] {CONTATO}).putExtra(Intent.EXTRA_TEXT, texto("O que aconteceu:") + "\n\n");
        // Só apps de e-mail; sem nenhum, qualquer app que receba o arquivo.
        envio.setSelector(new Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:")));
        try {
            tela.startActivity(envio);
        } catch (ActivityNotFoundException semEmail) {
            envio.setSelector(null);
            dizer(tela, com(texto("Envie para {}"), CONTATO));
            tela.startActivity(Intent.createChooser(envio, texto("Enviar relatório")).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
        }
    }

    private static void escolherLugar(Activity tela) {
        try {
            tela.startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("text/plain").putExtra(Intent.EXTRA_TITLE, Relatorio.NOME), SALVAR);
        } catch (ActivityNotFoundException semArquivos) {
            dizer(tela, texto("Este aparelho não tem um app de arquivos. Use Enviar por e-mail."));
        }
    }

    static void salvar(Activity tela, Uri onde) {
        Context app = tela.getApplicationContext();
        // O lugar escolhido pode ser na nuvem, e gravar lá demora.
        new Thread(() -> {
            boolean salvo;
            try (OutputStream saida = app.getContentResolver().openOutputStream(onde)) {
                saida.write(Nativo.relatorio().getBytes("UTF-8"));
                salvo = true;
            } catch (IOException | RuntimeException falha) {
                salvo = false;
            }
            String resposta = salvo ? texto("Relatório salvo.") : texto("Não foi possível salvar o relatório.");
            tela.runOnUiThread(() -> Toast.makeText(app, resposta, Toast.LENGTH_LONG).show());
        }).start();
    }

    private static void dizer(Activity tela, String texto) {
        Toast.makeText(tela, texto, Toast.LENGTH_LONG).show();
    }

    private static TextView escrever(Activity tela, String texto, int tamanho, Typeface letra, int cor) {
        TextView t = new TextView(tela);
        t.setText(texto);
        t.setTextSize(tamanho);
        t.setTypeface(letra);
        t.setTextColor(cor);
        return t;
    }

    private static TextView botao(Activity tela, String texto, Typeface letra, boolean cheio, View.OnClickListener acao) {
        TextView b = escrever(tela, texto, 16, letra, cheio ? 0xFF0C0D10 : 0xFFFFFFFF);
        GradientDrawable forma = new GradientDrawable();
        forma.setCornerRadius(dp(tela, 10));
        forma.setColor(cheio ? 0xFFFFFFFF : 0xFF2D2F34);
        b.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33808080), forma, null));
        b.setGravity(Gravity.CENTER);
        b.setMinHeight(dp(tela, 48));
        b.setPadding(dp(tela, 20), 0, dp(tela, 20), 0);
        b.setOnClickListener(acao);
        b.setFocusable(true);
        anunciarComoBotao(b);
        return b;
    }

    /** Para os leitores de tela. */
    static void anunciarComoBotao(View alvo) {
        alvo.setAccessibilityDelegate(new View.AccessibilityDelegate() {
            @Override
            public void onInitializeAccessibilityNodeInfo(View v, android.view.accessibility.AccessibilityNodeInfo info) {
                super.onInitializeAccessibilityNodeInfo(v, info);
                info.setClassName("android.widget.Button");
            }
        });
    }

    private static int dp(Context onde, int valor) {
        return Math.round(valor * onde.getResources().getDisplayMetrics().density);
    }
}
