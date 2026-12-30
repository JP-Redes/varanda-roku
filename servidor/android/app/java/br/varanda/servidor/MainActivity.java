package br.varanda.servidor;

import static br.varanda.servidor.Nativo.com;
import static br.varanda.servidor.Nativo.texto;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.animation.DecelerateInterpolator;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

/** Tela de ligar e, com o servidor ligado, o painel. O servidor só liga quando a pessoa pede. */
public final class MainActivity extends Activity {
    private static final int FUNDO = 0xFF111318;
    private static final int CARTAO = 0xFF212328;
    private static final int BOTAO = 0xFF2D2F34;
    private static final int SUAVE = 0xFFA3A5AB;
    private static final int CLARO = 0xFFC6C8CC;
    private static final int TINTA = 0xFF0C0D10;
    private WebView painel;
    private ScrollView inicio;
    private MarcaView marca;
    private TextView titulo;
    private TextView resumo;
    private TextView ligar;
    private TextView configurar;
    private TextView versao;
    private Typeface texto;
    private Typeface forte;
    private Typeface letreiro;
    private String aberto;
    private FrameLayout tela;
    /** Onde o painel está; ele marca a tela Serviços da TV no próprio endereço. */
    private String pagina = "";
    private final Runnable aviso = this::atualizar;
    /** A pessoa entrou pelo botão dos serviços: o painel já abre neles. */
    private boolean servicos;
    private boolean entrou;
    private View[] partes;

    @Override
    protected void onCreate(Bundle estado) {
        super.onCreate(estado);
        Registros.preparar(this);
        texto = Typeface.createFromAsset(getAssets(), "text.ttf");
        forte = Typeface.createFromAsset(getAssets(), "strong.ttf");
        letreiro = Typeface.createFromAsset(getAssets(), "titulo.ttf");
        tela = new FrameLayout(this);
        tela.setBackgroundColor(FUNDO);
        servicos = estado != null && estado.getBoolean("servicos");
        montarPainel();
        tela.addView(montarInicio());
        if (Build.VERSION.SDK_INT >= 30) {
            tela.setOnApplyWindowInsetsListener((v, bordas) -> {
                android.graphics.Insets b = bordas.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(b.left, b.top, b.right, b.bottom);
                return bordas;
            });
        }
        setContentView(tela);
        if (Build.VERSION.SDK_INT >= 33) requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, 0);
    }

    private void montarPainel() {
        painel = new WebView(this);
        painel.setBackgroundColor(FUNDO);
        painel.getSettings().setJavaScriptEnabled(true);
        painel.getSettings().setDomStorageEnabled(true);
        painel.getSettings().setAllowFileAccess(false);
        painel.getSettings().setUserAgentString(painel.getSettings().getUserAgentString() + " VarandaServidor");
        painel.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest pedido) {
                if ("varanda".equals(pedido.getUrl().getScheme())) {
                    Registros.mostrar(MainActivity.this, texto, forte, letreiro);
                    return true;
                }
                if ("127.0.0.1".equals(pedido.getUrl().getHost())) return false;
                // As páginas dos serviços abrem no navegador, onde a pessoa já tem as senhas.
                String tipo = pedido.getUrl().getScheme();
                if (!"https".equals(tipo) && !"http".equals(tipo)) return true;
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, pedido.getUrl()));
                } catch (ActivityNotFoundException semNavegador) {
                    Toast.makeText(MainActivity.this, texto("Este aparelho não tem navegador."), Toast.LENGTH_LONG).show();
                }
                return true;
            }

            @Override
            public void doUpdateVisitedHistory(WebView view, String endereco, boolean recarregou) {
                pagina = endereco;
            }

            /** Com pouca memória, o Android encerra só o processo que desenha o painel. Sem isto, o servidor cairia junto. */
            @Override
            public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detalhe) {
                Nativo.anotar("O painel foi encerrado pelo Android e será aberto de novo.");
                if (view != painel) return true;
                servicos = emServicos();
                view.animate().cancel();
                tela.removeView(view);
                view.destroy();
                montarPainel();
                aberto = null;
                inicio.setVisibility(View.VISIBLE);
                entrar();
                atualizar();
                return true;
            }
        });
        painel.setVisibility(View.INVISIBLE);
        tela.addView(painel, 0);
    }

    private boolean emServicos() {
        return aberto != null && pagina.contains("?servicos");
    }

    @Override
    protected void onSaveInstanceState(Bundle estado) {
        super.onSaveInstanceState(estado);
        estado.putBoolean("servicos", servicos || emServicos());
    }

    /** Tudo no mesmo lugar em que o painel mostra: ao ligar, um dá lugar ao outro sem nada pular. */
    private View montarInicio() {
        LinearLayout coluna = new LinearLayout(this);
        coluna.setOrientation(LinearLayout.VERTICAL);
        coluna.setPadding(dp(24), dp(22), dp(24), dp(24));
        LinearLayout topo = new LinearLayout(this);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        topo.setMinimumHeight(dp(48));
        topo.addView(new MarcaView(this, true, dp(28)), new LinearLayout.LayoutParams(dp(32), dp(28)));
        TextView nome = escrever(30, letreiro, 0xFFFFFFFF);
        nome.setText("Varanda");
        nome.setPadding(dp(12), 0, 0, 0);
        topo.addView(nome);
        coluna.addView(topo, medida(ViewGroup.LayoutParams.MATCH_PARENT, 0));

        FrameLayout quadro = new FrameLayout(this) {
            @Override
            protected void onMeasure(int largura, int altura) {
                // Com o celular deitado, o quadro deixa lugar para o botão.
                int alto = Math.min(MeasureSpec.getSize(largura) * 112 / 160, getResources().getDisplayMetrics().heightPixels / 2);
                super.onMeasure(largura, MeasureSpec.makeMeasureSpec(alto, MeasureSpec.EXACTLY));
            }
        };
        quadro.setBackground(forma(CARTAO));
        marca = new MarcaView(this, false, dp(102));
        quadro.addView(marca, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        coluna.addView(quadro, medida(ViewGroup.LayoutParams.MATCH_PARENT, 14));

        titulo = escrever(31, letreiro, 0xFFFFFFFF);
        if (Build.VERSION.SDK_INT >= 28) titulo.setAccessibilityHeading(true);
        coluna.addView(titulo, medida(ViewGroup.LayoutParams.MATCH_PARENT, 22));
        resumo = escrever(18, texto, SUAVE);
        resumo.setLineSpacing(0, 1.15f);
        coluna.addView(resumo, medida(ViewGroup.LayoutParams.MATCH_PARENT, 4));
        ligar = botao(TINTA, 0xFFFFFFFF, v -> {
            servicos = false;
            iniciar();
        });
        coluna.addView(ligar, medida(ViewGroup.LayoutParams.MATCH_PARENT, 24));
        configurar = botao(0xFFFFFFFF, BOTAO, v -> {
            if (ServerService.pedido) return;
            servicos = true;
            iniciar();
        });
        configurar.setText(texto("Serviços da TV"));
        coluna.addView(configurar, medida(ViewGroup.LayoutParams.MATCH_PARENT, 10));

        versao = escrever(15, texto, SUAVE);
        versao.setText(com(texto("Versão {}"), numeroDaVersao()));
        coluna.addView(versao, medida(ViewGroup.LayoutParams.MATCH_PARENT, 26));
        TextView procurar = ligacao("Procurar atualização", v -> {
            versao.setText(texto("Procurando"));
            Atualizacao.procurar(this, resposta -> versao.setText(resposta.isEmpty() ? com(texto("Versão {}"), numeroDaVersao()) : resposta));
        });
        coluna.addView(procurar, medida(ViewGroup.LayoutParams.WRAP_CONTENT, 0));
        TextView registros = ligacao("Registros", v -> Registros.mostrar(this, texto, forte, letreiro));
        coluna.addView(registros, medida(ViewGroup.LayoutParams.WRAP_CONTENT, 0));
        partes = new View[] {titulo, resumo, ligar, configurar, versao, procurar, registros};
        inicio = new ScrollView(this);
        inicio.setFillViewport(true);
        inicio.setBackgroundColor(FUNDO);
        inicio.addView(coluna);
        return inicio;
    }

    private GradientDrawable forma(int cor) {
        GradientDrawable forma = new GradientDrawable();
        forma.setColor(cor);
        forma.setCornerRadius(dp(10));
        return forma;
    }

    private TextView botao(int letra, int fundo, View.OnClickListener acao) {
        TextView b = escrever(18, forte, letra);
        b.setGravity(Gravity.CENTER);
        b.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33808080), forma(fundo), null));
        b.setMinHeight(dp(56));
        tocavel(b, acao);
        afundar(b);
        return b;
    }

    /** Um texto sublinhado que responde ao toque. */
    private TextView ligacao(String rotulo, View.OnClickListener acao) {
        TextView t = escrever(16, texto, CLARO);
        t.setText(texto(rotulo));
        t.setPaintFlags(t.getPaintFlags() | Paint.UNDERLINE_TEXT_FLAG);
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setMinHeight(dp(48));
        tocavel(t, acao);
        return t;
    }

    private TextView escrever(int tamanho, Typeface letra, int cor) {
        TextView t = new TextView(this);
        t.setTextSize(tamanho);
        t.setTypeface(letra);
        t.setTextColor(cor);
        return t;
    }

    private void tocavel(TextView alvo, View.OnClickListener acao) {
        alvo.setOnClickListener(acao);
        alvo.setFocusable(true);
        Registros.anunciarComoBotao(alvo);
    }

    /** O botão encolhe um pouco enquanto está apertado. */
    private void afundar(View alvo) {
        alvo.setOnTouchListener((v, toque) -> {
            int acao = toque.getActionMasked();
            if (acao == MotionEvent.ACTION_DOWN) v.animate().scaleX(.96f).scaleY(.96f).setStartDelay(0).setDuration(90);
            else if (acao == MotionEvent.ACTION_UP || acao == MotionEvent.ACTION_CANCEL) v.animate().scaleX(1).scaleY(1).setStartDelay(0).setDuration(160);
            return false;
        });
    }

    private LinearLayout.LayoutParams medida(int largura, int acima) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(largura, ViewGroup.LayoutParams.WRAP_CONTENT);
        p.topMargin = dp(acima);
        return p;
    }

    private int dp(int valor) {
        return Math.round(valor * getResources().getDisplayMetrics().density);
    }

    private String numeroDaVersao() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException impossivel) {
            return "";
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        ServerService.aoMudar = aviso;
        painel.onResume();
        atualizar();
        Atualizacao.procurarSozinho(this);
    }

    @Override
    protected void onStop() {
        // Ao recriar, a tela nova pode ter começado antes de esta parar.
        if (ServerService.aoMudar == aviso) ServerService.aoMudar = null;
        painel.onPause();
        super.onStop();
    }

    private void iniciar() {
        ServerService.falhou = false;
        ServerService.pedido = true;
        Intent servico = new Intent(this, ServerService.class);
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(servico);
        else startService(servico);
        atualizar();
    }

    private void atualizar() {
        String endereco = ServerService.painel;
        if (endereco != null) {
            if (!endereco.equals(aberto)) mostrarPainel(endereco);
            return;
        }
        boolean voltou = aberto != null;
        if (voltou || ServerService.falhou) ServerService.pedido = false;
        boolean ligando = ServerService.pedido;
        aberto = null;
        painel.animate().cancel();
        painel.setVisibility(View.INVISIBLE);
        // O endereço do servidor religado só muda depois do #: sem limpar, o painel antigo continuaria dizendo "desligado".
        if (voltou) painel.loadUrl("about:blank");
        if (voltou || !entrou) entrar();
        entrou = true;
        inicio.setVisibility(View.VISIBLE);
        marca.acender(ligando);
        marca.esperar(ligando);
        titulo.setText(ligando ? texto("Ligando") : ServerService.falhou ? texto("O servidor não ligou") : texto("Servidor desligado"));
        resumo.setText(ligando ? texto("Preparando a conexão com a TV.")
            : ServerService.falhou ? texto("Feche outros apps de torrent, confira se há espaço livre no aparelho e tente de novo.")
            : texto("Ligue para a TV tocar torrents por este aparelho."));
        ligar.setText(ServerService.falhou ? texto("Tentar de novo") : texto("Ligar o servidor"));
        ligar.setVisibility(ligando ? View.INVISIBLE : View.VISIBLE);
        configurar.setVisibility(ligar.getVisibility());
    }

    /** Carrega o painel por trás e só troca de tela quando o logo termina de acender. */
    private void mostrarPainel(String endereco) {
        aberto = endereco;
        painel.loadUrl(servicos ? endereco.replace("/#", "/?servicos#") : endereco);
        servicos = false;
        marca.acender(true);
        inicio.postDelayed(() -> {
            if (!endereco.equals(aberto)) return;
            painel.setAlpha(0f);
            painel.setVisibility(View.VISIBLE);
            painel.bringToFront();
            painel.animate().alpha(1f).setDuration(240).withEndAction(() -> {
                inicio.setVisibility(View.INVISIBLE);
                marca.esperar(false);
            });
        }, MarcaView.DURACAO);
    }

    /** Os textos entram um depois do outro. */
    private void entrar() {
        for (int i = 0; i < partes.length; i++) {
            partes[i].animate().cancel();
            partes[i].setAlpha(0f);
            partes[i].setTranslationY(dp(16));
            partes[i].animate().alpha(1f).translationY(0).setStartDelay(60L * i).setDuration(320).setInterpolator(new DecelerateInterpolator());
        }
    }

    /** Voltar fecha a pergunta aberta no painel, depois sai de Serviços da TV e só então do app. */
    @Override
    public void onBackPressed() {
        if (aberto == null) {
            super.onBackPressed();
            return;
        }
        painel.evaluateJavascript("window.voltarNoApp ? voltarNoApp() : false", tratou -> {
            if (!"true".equals(tratou)) super.onBackPressed();
        });
    }

    @Override
    protected void onActivityResult(int pedido, int resultado, Intent dados) {
        super.onActivityResult(pedido, resultado, dados);
        if (pedido == Registros.SALVAR && resultado == RESULT_OK && dados != null) Registros.salvar(this, dados.getData());
    }

    @Override
    protected void onDestroy() {
        painel.destroy();
        super.onDestroy();
    }
}
