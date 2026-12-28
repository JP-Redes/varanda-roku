package br.varanda.servidor;

import static br.varanda.servidor.Nativo.texto;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;

/** Mantém o servidor ligado com a tela apagada. */
public final class ServerService extends Service {
    static final String DESLIGAR = "desligar";
    private static final long GIGA = 1L << 30;

    /** Endereço do painel; nulo enquanto desligado. Lido só na thread principal. */
    static String painel;
    static boolean falhou;
    /** A pessoa pediu para ligar e a resposta ainda não veio. Fica aqui porque a tela pode ser recriada no meio. */
    static boolean pedido;
    static Runnable aoMudar;

    private PowerManager.WakeLock acordado;
    private WifiManager.WifiLock wifi;
    private ConnectivityManager.NetworkCallback rede;
    private boolean ligando;

    @Override
    public void onCreate() {
        super.onCreate();
        Registros.preparar(this);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        mostrarAviso();
        if (intent != null && DESLIGAR.equals(intent.getAction())) {
            if (ligando) new Thread(Nativo::desligar).start();
            else encerrar();
        } else if (!ligando) {
            ligando = true;
            segurar();
            new Thread(this::rodar).start();
        }
        return START_NOT_STICKY;
    }

    private void rodar() {
        long livre = getCacheDir().getUsableSpace();
        String endereco = Nativo.ligar(getFilesDir().getPath(), getCacheDir().getPath() + "/video", Math.min(4 * GIGA, livre / 2), Build.MODEL);
        Handler principal = new Handler(Looper.getMainLooper());
        principal.post(() -> publicar(endereco, endereco == null));
        if (endereco != null) Nativo.esperar();
        principal.post(this::encerrar);
    }

    private static void publicar(String endereco, boolean erro) {
        painel = endereco;
        pedido = false;
        falhou = erro;
        if (aoMudar != null) aoMudar.run();
    }

    private void encerrar() {
        // Já parou: sem isto, onDestroy poderia desligar um servidor que a pessoa acabou de religar.
        ligando = false;
        publicar(null, falhou);
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private void segurar() {
        acordado = ((PowerManager) getSystemService(POWER_SERVICE)).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "varanda:servidor");
        acordado.acquire();
        wifi = ((WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE)).createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "varanda:servidor");
        wifi.acquire();
        // Fora do Wi-Fi a TV não alcança o servidor, e o torrent gastaria a internet móvel.
        rede = new ConnectivityManager.NetworkCallback() {
            @Override
            public void onLost(Network perdida) {
                Nativo.anotar("O aparelho saiu do Wi-Fi.");
                new Thread(Nativo::pararVideo).start();
            }
        };
        NetworkRequest casa = new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build();
        getSystemService(ConnectivityManager.class).registerNetworkCallback(casa, rede);
    }

    private void mostrarAviso() {
        NotificationManager avisos = getSystemService(NotificationManager.class);
        Notification.Builder aviso;
        if (Build.VERSION.SDK_INT >= 26) {
            avisos.createNotificationChannel(new NotificationChannel("servidor", texto("Servidor ligado"), NotificationManager.IMPORTANCE_LOW));
            aviso = new Notification.Builder(this, "servidor");
        } else {
            aviso = new Notification.Builder(this);
        }
        PendingIntent abrir = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent parar = PendingIntent.getService(this, 1, new Intent(this, ServerService.class).setAction(DESLIGAR), PendingIntent.FLAG_IMMUTABLE);
        aviso.setSmallIcon(R.drawable.marca).setContentTitle(texto("Servidor ligado")).setContentText(texto("A TV pode tocar torrents por este aparelho."))
            .setContentIntent(abrir).setOngoing(true).addAction(new Notification.Action.Builder(null, texto("Desligar"), parar).build());
        if (Build.VERSION.SDK_INT >= 29) startForeground(1, aviso.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
        else startForeground(1, aviso.build());
    }

    @Override
    public void onDestroy() {
        if (acordado != null) acordado.release();
        if (wifi != null) wifi.release();
        if (rede != null) getSystemService(ConnectivityManager.class).unregisterNetworkCallback(rede);
        if (ligando) new Thread(Nativo::desligar).start();
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
