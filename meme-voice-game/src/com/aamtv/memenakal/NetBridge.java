package com.aamtv.memenakal;

import android.content.Context;
import android.net.wifi.WifiManager;
import android.webkit.JavascriptInterface;

import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Local Wi-Fi / hotspot multiplayer. One phone hosts a TCP server, up to 3 others join.
 * Frames are length-prefixed UTF-8 JSON strings. The host also sends a UDP beacon so
 * joiners can find it automatically.
 */
public class NetBridge {
    static final int TCP_PORT = 47777;
    static final int UDP_PORT = 47778;
    static final int MAX_CLIENTS = 3;

    final MainActivity act;
    ServerSocket server;
    final Map<String, Peer> peers = new ConcurrentHashMap<>();
    Peer hostConn;
    volatile boolean hosting, scanning, beaconing;
    String hostName = "Host";
    DatagramSocket scanSock;
    WifiManager.MulticastLock mlock;
    int nextId = 1;

    NetBridge(MainActivity a) { act = a; }

    class Peer {
        final String id;
        final Socket sock;
        final DataOutputStream out;
        final ExecutorService writer = Executors.newSingleThreadExecutor();
        volatile boolean alive = true;

        Peer(String id, Socket s) throws Exception {
            this.id = id;
            sock = s;
            s.setTcpNoDelay(true);
            s.setKeepAlive(true);
            out = new DataOutputStream(new BufferedOutputStream(s.getOutputStream(), 65536));
        }

        void send(final String msg) {
            if (!alive) return;
            writer.execute(new Runnable() {
                public void run() {
                    try {
                        byte[] b = msg.getBytes(StandardCharsets.UTF_8);
                        out.writeInt(b.length);
                        out.write(b);
                        out.flush();
                    } catch (Exception e) {
                        close();
                    }
                }
            });
        }

        void readLoop(final boolean isHostSide) {
            new Thread(new Runnable() {
                public void run() {
                    try {
                        DataInputStream in = new DataInputStream(new BufferedInputStream(sock.getInputStream(), 65536));
                        while (alive) {
                            int len = in.readInt();
                            if (len < 0 || len > 20_000_000) break;
                            byte[] b = new byte[len];
                            in.readFully(b);
                            act.js("NetIn", isHostSide ? id : "host", new String(b, StandardCharsets.UTF_8));
                        }
                    } catch (Exception ignored) {
                    }
                    close();
                }
            }).start();
        }

        void close() {
            if (!alive) return;
            alive = false;
            try { sock.close(); } catch (Exception ignored) {}
            writer.shutdown();
            if (peers.remove(id) != null) act.js("NetEvent", "peerLeft", id);
            if (this == hostConn) { hostConn = null; act.js("NetEvent", "disconnected", ""); }
        }
    }

    // ------------------------------------------------------------------ host side
    @JavascriptInterface
    public String hostStart(String name) {
        stopAll();
        hostName = name == null ? "Host" : name;
        try {
            server = new ServerSocket();
            server.setReuseAddress(true);
            server.bind(new InetSocketAddress(TCP_PORT));
        } catch (Exception e) {
            return "";
        }
        hosting = true;
        new Thread(new Runnable() {
            public void run() {
                while (hosting) {
                    try {
                        Socket s = server.accept();
                        if (peers.size() >= MAX_CLIENTS) {
                            Peer tmp = new Peer("x", s);
                            tmp.send("{\"t\":\"full\"}");
                            Thread.sleep(300);
                            s.close();
                            continue;
                        }
                        String id = "p" + (nextId++);
                        Peer p = new Peer(id, s);
                        peers.put(id, p);
                        act.js("NetEvent", "peerJoin", id);
                        p.readLoop(true);
                    } catch (Exception e) {
                        if (!hosting) break;
                    }
                }
            }
        }).start();
        startBeacon();
        return localIp();
    }

    void startBeacon() {
        beaconing = true;
        new Thread(new Runnable() {
            public void run() {
                DatagramSocket ds = null;
                try {
                    ds = new DatagramSocket();
                    ds.setBroadcast(true);
                    while (beaconing) {
                        JSONObject o = new JSONObject();
                        o.put("game", "memenakal");
                        o.put("name", hostName);
                        o.put("ip", localIp());
                        o.put("players", peers.size() + 1);
                        byte[] b = o.toString().getBytes(StandardCharsets.UTF_8);
                        for (InetAddress addr : broadcastAddrs()) {
                            try { ds.send(new DatagramPacket(b, b.length, addr, UDP_PORT)); } catch (Exception ignored) {}
                        }
                        Thread.sleep(1000);
                    }
                } catch (Exception ignored) {
                } finally {
                    if (ds != null) ds.close();
                }
            }
        }).start();
    }

    @JavascriptInterface
    public void setLobbyOpen(boolean open) {
        if (!open) beaconing = false;
        else if (hosting && !beaconing) startBeacon();
    }

    @JavascriptInterface
    public void broadcast(String msg) {
        for (Peer p : peers.values()) p.send(msg);
    }

    @JavascriptInterface
    public void sendTo(String id, String msg) {
        Peer p = peers.get(id);
        if (p != null) p.send(msg);
    }

    @JavascriptInterface
    public void kick(String id) {
        Peer p = peers.get(id);
        if (p != null) p.close();
    }

    // ------------------------------------------------------------------ client side
    @JavascriptInterface
    public void join(final String ip) {
        leave();
        new Thread(new Runnable() {
            public void run() {
                try {
                    Socket s = new Socket();
                    s.connect(new InetSocketAddress(ip.trim(), TCP_PORT), 6000);
                    hostConn = new Peer("host", s);
                    act.js("NetEvent", "connected", ip);
                    hostConn.readLoop(false);
                } catch (Exception e) {
                    act.js("NetEvent", "error", "Host se connect nahi hua: " + e.getMessage());
                }
            }
        }).start();
    }

    @JavascriptInterface
    public void send(String msg) {
        Peer h = hostConn;
        if (h != null) h.send(msg);
    }

    @JavascriptInterface
    public void leave() {
        Peer h = hostConn;
        hostConn = null;
        if (h != null) { h.alive = false; try { h.sock.close(); } catch (Exception ignored) {} }
    }

    @JavascriptInterface
    public void scanStart() {
        scanStop();
        scanning = true;
        try {
            WifiManager wm = (WifiManager) act.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
            if (wm != null) { mlock = wm.createMulticastLock("memenakal"); mlock.setReferenceCounted(false); mlock.acquire(); }
        } catch (Exception ignored) {}
        new Thread(new Runnable() {
            public void run() {
                try {
                    scanSock = new DatagramSocket(null);
                    scanSock.setReuseAddress(true);
                    scanSock.setBroadcast(true);
                    scanSock.bind(new InetSocketAddress(UDP_PORT));
                    byte[] buf = new byte[2048];
                    while (scanning) {
                        DatagramPacket pk = new DatagramPacket(buf, buf.length);
                        scanSock.receive(pk);
                        String s = new String(pk.getData(), 0, pk.getLength(), StandardCharsets.UTF_8);
                        try {
                            JSONObject o = new JSONObject(s);
                            if (!"memenakal".equals(o.optString("game"))) continue;
                            o.put("ip", pk.getAddress().getHostAddress());
                            act.js("NetEvent", "hostFound", o.toString());
                        } catch (Exception ignored) {}
                    }
                } catch (Exception ignored) {
                }
            }
        }).start();
    }

    @JavascriptInterface
    public void scanStop() {
        scanning = false;
        if (scanSock != null) { scanSock.close(); scanSock = null; }
        if (mlock != null && mlock.isHeld()) mlock.release();
    }

    @JavascriptInterface
    public void stopAll() {
        hosting = false;
        beaconing = false;
        scanStop();
        try { if (server != null) server.close(); } catch (Exception ignored) {}
        server = null;
        for (Peer p : peers.values()) p.close();
        peers.clear();
        leave();
    }

    // ------------------------------------------------------------------ utils
    @JavascriptInterface
    public String localIp() {
        String best = "";
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!ni.isUp() || ni.isLoopback()) continue;
                for (InetAddress a : Collections.list(ni.getInetAddresses())) {
                    if (!(a instanceof Inet4Address)) continue;
                    String ip = a.getHostAddress();
                    String n = ni.getName();
                    if (n.startsWith("wlan") || n.startsWith("ap") || n.startsWith("swlan")) return ip;
                    if (best.isEmpty() && !n.startsWith("rmnet") && !n.startsWith("ccmni")) best = ip;
                }
            }
        } catch (Exception ignored) {}
        return best;
    }

    java.util.List<InetAddress> broadcastAddrs() {
        java.util.List<InetAddress> list = new java.util.ArrayList<>();
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!ni.isUp() || ni.isLoopback()) continue;
                for (java.net.InterfaceAddress ia : ni.getInterfaceAddresses()) {
                    if (ia.getBroadcast() != null) list.add(ia.getBroadcast());
                }
            }
            list.add(InetAddress.getByName("255.255.255.255"));
        } catch (Exception ignored) {}
        return list;
    }
}
