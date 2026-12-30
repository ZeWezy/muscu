import AVFoundation
import UIKit

/// Lecture de code-barres en direct. Rend le code, ou "" si on ferme.
final class ScanController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let session = AVCaptureSession()
    private let file = DispatchQueue(label: "muscu.camera")
    private var fin: ((String) -> Void)?
    private var couche: AVCaptureVideoPreviewLayer?
    private var lampe: AVCaptureDevice?

    init(fin: @escaping (String) -> Void) {
        self.fin = fin
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError() }

    static func autorise() async -> Bool {
        AVCaptureDevice.default(for: .video) != nil ? await AVCaptureDevice.requestAccess(for: .video) : false
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let cam = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
              let entree = try? AVCaptureDeviceInput(device: cam), session.canAddInput(entree) else { return }
        lampe = cam
        session.addInput(entree)
        let sortie = AVCaptureMetadataOutput()
        guard session.canAddOutput(sortie) else { return }
        session.addOutput(sortie)
        sortie.setMetadataObjectsDelegate(self, queue: .main)
        sortie.metadataObjectTypes = [.ean13, .ean8, .upce].filter(sortie.availableMetadataObjectTypes.contains)
        // Le double capteur passe seul en gros plan quand le code est très près.
        if (try? cam.lockForConfiguration()) != nil {
            if let z = cam.virtualDeviceSwitchOverVideoZoomFactors.first { cam.videoZoomFactor = CGFloat(truncating: z) }
            cam.unlockForConfiguration()
        }
        let c = AVCaptureVideoPreviewLayer(session: session)
        c.videoGravity = .resizeAspectFill
        view.layer.addSublayer(c)
        couche = c

        let texte = UILabel()
        texte.text = "Place le code-barres dans l’image"
        texte.textColor = .white
        texte.font = .preferredFont(forTextStyle: .headline)
        let fermer = bouton("Fermer", #selector(ferme)), lum = bouton("Lampe", #selector(eclaire))
        lum.isHidden = !cam.hasTorch
        let barre = UIStackView(arrangedSubviews: [lum, fermer])
        barre.spacing = 12
        for v in [texte, barre] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        NSLayoutConstraint.activate([
            texte.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            texte.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            barre.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            barre.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
        ])
    }

    private func bouton(_ t: String, _ a: Selector) -> UIButton {
        var c = UIButton.Configuration.filled()
        c.title = t
        c.cornerStyle = .capsule
        c.baseBackgroundColor = UIColor(white: 0.12, alpha: 0.85)
        c.contentInsets = .init(top: 14, leading: 24, bottom: 14, trailing: 24)
        let b = UIButton(configuration: c)
        b.addTarget(self, action: a, for: .touchUpInside)
        return b
    }

    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); couche?.frame = view.bounds }

    override func viewWillAppear(_ a: Bool) {
        super.viewWillAppear(a)
        let s = session
        file.async { s.startRunning() }
    }

    override func viewDidDisappear(_ a: Bool) {
        super.viewDidDisappear(a)
        let s = session
        file.async { s.stopRunning() }
        rendre("")
    }

    @objc private func ferme() { dismiss(animated: true) }

    @objc private func eclaire() {
        guard let l = lampe, l.hasTorch, (try? l.lockForConfiguration()) != nil else { return }
        l.torchMode = l.torchMode == .on ? .off : .on
        l.unlockForConfiguration()
    }

    private func rendre(_ c: String) { fin?(c); fin = nil }

    func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput objets: [AVMetadataObject], from c: AVCaptureConnection) {
        guard let x = objets.first as? AVMetadataMachineReadableCodeObject, let code = x.stringValue else { return }
        rendre(x.type == .upce ? Self.upca(code) : code)
        dismiss(animated: true)
    }

    /// UPC-E est une forme courte : les fiches produits utilisent la forme longue.
    static func upca(_ e: String) -> String {
        let d = Array(e)
        guard d.count == 8 else { return e }
        let n = d[0], m = d[1...6].map { $0 }, k = d[7]
        let corps: String
        switch m[5] {
        case "0", "1", "2": corps = "\(m[0])\(m[1])\(m[5])0000\(m[2])\(m[3])\(m[4])"
        case "3": corps = "\(m[0])\(m[1])\(m[2])00000\(m[3])\(m[4])"
        case "4": corps = "\(m[0])\(m[1])\(m[2])\(m[3])00000\(m[4])"
        default: corps = "\(m[0])\(m[1])\(m[2])\(m[3])\(m[4])0000\(m[5])"
        }
        return "\(n)\(corps)\(k)"
    }
}
