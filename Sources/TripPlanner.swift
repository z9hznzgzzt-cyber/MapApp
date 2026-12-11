import SwiftUI
import UserNotifications

struct PlannedTrip: Identifiable, Codable {
    let id: UUID
    let destination: Destination
    let time: Date
    let byArrival: Bool
    let duration: TimeInterval
    var departure: Date { byArrival ? time.addingTimeInterval(-duration) : time }
    var reminder: Date { departure.addingTimeInterval(-600) }
}

@MainActor
final class TripPlanner: ObservableObject {
    @Published private(set) var trips: [PlannedTrip]
    @Published var notice: String?
    private static let storageKey = "plannedTrips.v1"
    private let center = UNUserNotificationCenter.current()

    init() {
        let data = UserDefaults.standard.data(forKey: Self.storageKey) ?? Data()
        trips = ((try? JSONDecoder().decode([PlannedTrip].self, from: data)) ?? [])
            .filter { $0.departure > Date() }
    }

    private func persist(_ values: [PlannedTrip]) -> Bool {
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(values), forKey: Self.storageKey)
            trips = values
            return true
        } catch {
            notice = "Não foi possível salvar a alteração."
            return false
        }
    }

    func remove(_ trip: PlannedTrip) {
        guard persist(trips.filter { $0.id != trip.id }) else { return }
        center.removePendingNotificationRequests(withIdentifiers: [trip.id.uuidString])
    }

    func save(_ trip: PlannedTrip) -> Bool {
        guard trip.departure > Date(),
              persist((trips.filter { $0.departure > Date() } + [trip]).sorted { $0.departure < $1.departure }) else { return false }
        Task { await scheduleReminder(trip) }
        return true
    }

    private func scheduleReminder(_ trip: PlannedTrip) async {
        do {
            guard trip.reminder > Date() else {
                notice = "Viagem salva. Faltam menos de 10 minutos para a saída."
                return
            }
            let settings = await center.notificationSettings()
            var allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            if settings.authorizationStatus == .notDetermined {
                allowed = try await center.requestAuthorization(options: [.alert, .sound])
            }
            guard trips.contains(where: { $0.id == trip.id }) else { return }
            guard allowed else {
                notice = "Viagem salva. Ative as notificações do Overlane em Ajustes para receber lembretes."
                return
            }
            let delay = trip.reminder.timeIntervalSinceNow
            guard delay > 0 else {
                notice = "Viagem salva. O horário do lembrete já passou."
                return
            }
            let content = UNMutableNotificationContent()
            content.body = "Sua viagem para \(trip.destination.name) está programada para iniciar em 10 minutos. Prepare-se."
            content.sound = .default
            let request = UNNotificationRequest(identifier: trip.id.uuidString, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
            try await center.add(request)
            if !trips.contains(where: { $0.id == trip.id }) {
                center.removePendingNotificationRequests(withIdentifiers: [trip.id.uuidString])
            }
        } catch {
            notice = "Viagem salva. Não foi possível agendar o lembrete."
        }
    }
}

struct TripScheduleSheet: View {
    let trip: TripRoute
    let confirm: (PlannedTrip) -> Void
    @State private var byArrival = false
    @State private var time = Date().addingTimeInterval(3600)

    var body: some View {
        VStack(spacing: 12) {
            Text("Programar viagem").font(.title2.bold())
            Picker("Horário", selection: $byArrival) {
                Text("Saída").tag(false)
                Text("Chegada").tag(true)
            }.pickerStyle(.segmented)
            DatePicker("Data", selection: $time, in: Date()..., displayedComponents: .date)
            DatePicker("Hora", selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden()
            let plan = PlannedTrip(id: UUID(), destination: trip.destination, time: time,
                                   byArrival: byArrival, duration: trip.expectedTravelTime)
            Button("Confirmar") { confirm(plan) }
                .buttonStyle(.borderedProminent).disabled(plan.departure <= Date())
        }.padding(24).presentationDetents([.height(440), .large])
    }
}
