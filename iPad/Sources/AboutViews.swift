import SwiftUI

struct PrivacyView: View {
    var body: some View {
        Form {
            Section("No account, no ads, no tracking") {
                Text("\(AppModel.name) has no server of its own. It collects no data about you or how you use it.")
            }
            Section("Your panel") {
                Text("Pages, notes and images stay on this iPad and on the Macs you pair. The location is removed from photos you add.")
            }
            Section("Connection to the Mac") {
                Text("The two devices communicate directly over your local network or cable. The connection is encrypted, and only paired devices are accepted.")
                Text("While connected, this iPad sees the Mac’s apps, the names of its shortcuts, the app in front, what is playing, and its sound, battery and system figures. The Mac receives the keys you tap and your panel.")
                Text("If you turn them on in the Mac app, it also sees what plays in the browser and your AI usage percentages and reset times.")
            }
            Section("Camera") {
                Text("Used only to read the code on the Mac. No image is saved.")
            }
            Section("Calendar and Reminders") {
                Text("The appointments and reminders widgets read the calendars and reminders on this device, only after you allow it. They are shown, never changed, saved or sent to the other device.")
            }
            Section("Weather") {
                Text("The weather widget and the city search use Open-Meteo. It receives the city name you type, an approximate location of the chosen city, and your IP address, and deletes its logs after 90 days. The app never asks where you are.")
                if let url = URL(string: "https://open-meteo.com/en/terms") { Link("Open-Meteo Terms and Privacy", destination: url) }
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CreditsView: View {
    var body: some View {
        Form {
            Section("Weather") {
                Text("Weather data by Open-Meteo, under the CC BY 4.0 license. Values are rounded.")
                if let url = URL(string: "https://open-meteo.com/") { Link("Open-Meteo", destination: url) }
                if let url = URL(string: "https://creativecommons.org/licenses/by/4.0/") { Link("CC BY 4.0", destination: url) }
            }
            Section("City names") {
                Text("City names come from GeoNames, under the CC BY 4.0 license.")
                if let url = URL(string: "https://www.geonames.org/") { Link("GeoNames", destination: url) }
            }
            Section("Code") {
                Text("The app contains no third-party code.")
            }
        }
        .navigationTitle("Licenses and Credits")
        .navigationBarTitleDisplayMode(.inline)
    }
}
