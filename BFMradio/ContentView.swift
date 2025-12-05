//
//  ContentView.swift
//  BFMradio
//
//  Created by Aleksey Kurepin on 06.12.2025.
//

import SwiftUI
import AVFoundation
import Combine

// MARK: - Radio Player Manager
class RadioPlayer: ObservableObject {
    @Published var isPlaying = false
    @Published var connectionStatus: ConnectionStatus = .disconnected

    private var player: AVPlayer?
    private var playerItem: AVPlayerItem?
    private var statusObserver: AnyCancellable?
    private var reconnectTimer: Timer?
    private let radioURL: URL

    enum ConnectionStatus {
        case connected
        case connecting
        case disconnected
        case error
    }

    init(urlString: String) {
        self.radioURL = URL(string: urlString)!
        setupAudioSession()
    }

    private func setupAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Ошибка настройки аудио сессии: \(error)")
        }
    }

    func togglePlayback() {
        if isPlaying {
            stop()
        } else {
            play()
        }
    }

    func play() {
        connectionStatus = .connecting

        playerItem = AVPlayerItem(url: radioURL)
        player = AVPlayer(playerItem: playerItem)

        // Наблюдаем за статусом воспроизведения
        observePlayerStatus()

        // Подписываемся на уведомления о проблемах с воспроизведением
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(playerStalled),
            name: .AVPlayerItemPlaybackStalled,
            object: playerItem
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(playerFailed),
            name: .AVPlayerItemFailedToPlayToEndTime,
            object: playerItem
        )

        player?.play()
        isPlaying = true
    }

    func stop() {
        player?.pause()
        player = nil
        playerItem = nil
        statusObserver?.cancel()
        reconnectTimer?.invalidate()
        isPlaying = false
        connectionStatus = .disconnected

        NotificationCenter.default.removeObserver(self)
    }

    private func observePlayerStatus() {
        statusObserver = player?.currentItem?.publisher(for: \.status)
            .sink { [weak self] status in
                DispatchQueue.main.async {
                    switch status {
                    case .readyToPlay:
                        self?.connectionStatus = .connected
                    case .failed:
                        self?.connectionStatus = .error
                        self?.attemptReconnect()
                    default:
                        break
                    }
                }
            }
    }

    @objc private func playerStalled() {
        print("Воспроизведение застопорилось, переподключаемся...")
        attemptReconnect()
    }

    @objc private func playerFailed() {
        print("Ошибка воспроизведения, переподключаемся...")
        attemptReconnect()
    }

    private func attemptReconnect() {
        guard isPlaying else { return }

        connectionStatus = .connecting
        player?.pause()

        // Ждём 2 секунды перед переподключением
        reconnectTimer?.invalidate()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            self?.reconnect()
        }
    }

    private func reconnect() {
        guard isPlaying else { return }

        print("Переподключение к радио...")

        // Создаём новый playerItem и переподключаемся
        playerItem = AVPlayerItem(url: radioURL)
        player?.replaceCurrentItem(with: playerItem)

        observePlayerStatus()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(playerStalled),
            name: .AVPlayerItemPlaybackStalled,
            object: playerItem
        )

        player?.play()
    }

    deinit {
        stop()
    }
}

// MARK: - Main View
struct ContentView: View {
    @StateObject private var radioPlayer = RadioPlayer(
        urlString: "https://bfm.hostingradio.ru/bfm256.mp3?radiostatistica=bfmru"
    )

    var body: some View {
        ZStack {
            // Градиентный фон
            LinearGradient(
                gradient: Gradient(colors: [
                    radioPlayer.isPlaying ? Color.blue : Color.gray,
                    radioPlayer.isPlaying ? Color.purple : Color.black
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: radioPlayer.isPlaying)

            VStack(spacing: 20) {
                // Индикатор статуса подключения
                StatusIndicator(status: radioPlayer.connectionStatus)
                    .opacity(radioPlayer.isPlaying ? 1 : 0)

                Spacer()

                // Главная кнопка
                Button(action: {
                    radioPlayer.togglePlayback()
                }) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.2))
                            .frame(width: 250, height: 250)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 200, height: 200)
                            .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)

                        Image(systemName: radioPlayer.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 120, height: 120)
                            .foregroundColor(radioPlayer.isPlaying ? .blue : .gray)
                    }
                }
                .scaleEffect(radioPlayer.isPlaying ? 1.0 : 0.95)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: radioPlayer.isPlaying)

                Spacer()

                // Текст статуса
                Text(radioPlayer.isPlaying ? "Радио включено" : "Нажмите для включения")
                    .font(.title3)
                    .foregroundColor(.white)
                    .padding(.bottom, 50)
            }
        }
    }
}

// MARK: - Status Indicator
struct StatusIndicator: View {
    let status: RadioPlayer.ConnectionStatus

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 12, height: 12)

            Text(statusText)
                .font(.subheadline)
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.2))
        .cornerRadius(20)
        .padding(.top, 50)
    }

    private var statusColor: Color {
        switch status {
        case .connected:
            return .green
        case .connecting:
            return .yellow
        case .disconnected:
            return .gray
        case .error:
            return .red
        }
    }

    private var statusText: String {
        switch status {
        case .connected:
            return "Подключено"
        case .connecting:
            return "Подключение..."
        case .disconnected:
            return "Отключено"
        case .error:
            return "Переподключение..."
        }
    }
}
