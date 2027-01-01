import AppKit
import MediaLibrary
import os

/// Reads thumbnails away from the main thread, and keeps the latest ones in memory.
@MainActor
final class Thumbnails {
    /// Touched only on the main thread; the reading itself just carries it along.
    private final class Job: @unchecked Sendable {
        var operation: Operation?
        var receivers: [ObjectIdentifier: (CGImage?) -> Void] = [:]
        /// Asked for before the cell is on the screen.
        var isAhead = false
    }

    private let media: URL
    private let files: LibraryFolder
    private let images = NSCache<NSString, CGImage>()
    private let queue = OperationQueue()
    private let fine = NSCache<NSString, CGImage>()
    private let fineQueue = OperationQueue()
    private var jobs: [String: Job] = [:]

    init(media: URL, files: LibraryFolder) {
        self.media = media
        self.files = files
        images.totalCostLimit = 500 << 20
        queue.maxConcurrentOperationCount = ProcessInfo.processInfo.activeProcessorCount
        queue.qualityOfService = .userInitiated
        fine.totalCostLimit = 200 << 20
        // Leaves room for the thumbnails, without which a place stays gray.
        fineQueue.maxConcurrentOperationCount = 4
        fineQueue.qualityOfService = .utility
    }

    func forget(_ path: String) { images.removeObject(forKey: path as NSString) }

    func forgetAll() {
        images.removeAllObjects()
        fine.removeAllObjects()
    }

    func ready(_ item: MediaItem) -> CGImage? { images.object(forKey: item.path as NSString) }

    /// The side to read for a place whose shorter side has this many pixels, or nil where the thumbnail is enough. Only two, so that few are read twice.
    private func fineSide(for shorter: CGFloat) -> Int? { shorter <= CGFloat(Decoding.thumbnailSide) ? nil : shorter <= 600 ? 600 : 900 }

    /// With the date of the file, as a changed photo needs a new one.
    private func fineKey(_ item: MediaItem, _ side: Int) -> NSString { "\(side) \(item.modified ?? 0) \(item.path)" as NSString }

    func readyFine(_ item: MediaItem, shorter: CGFloat) -> CGImage? { fineSide(for: shorter).flatMap { fine.object(forKey: fineKey(item, $0)) } }

    /// Read from the photo itself when its thumbnail would look blurred. Takes longer, so it waits until the photo stays in sight.
    func fine(_ item: MediaItem, shorter: CGFloat) async -> CGImage? {
        guard let side = fineSide(for: shorter) else { return nil }
        if let image = readyFine(item, shorter: shorter) { return image }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return nil }
        let isUnwanted = OSAllocatedUnfairLock(initialState: false)
        let image = await withTaskCancellationHandler {
            await withCheckedContinuation { waiting in
                fineQueue.addOperation { [media] in
                    waiting.resume(returning: isUnwanted.withLock { $0 } ? nil : Decoding.preview(of: item, in: media, side: side))
                }
            }
        } onCancel: {
            isUnwanted.withLock { $0 = true }
        }
        if let image { fine.setObject(image, forKey: fineKey(item, side), cost: image.bytesPerRow * image.height) }
        return Task.isCancelled ? nil : image
    }

    func read(_ item: MediaItem, for receiver: AnyObject, then done: @escaping (CGImage?) -> Void) {
        let job = job(for: item)
        job.receivers[ObjectIdentifier(receiver)] = done
        job.operation?.queuePriority = .high
    }

    func image(of item: MediaItem) async -> CGImage? {
        if let image = ready(item) { return image }
        // Never stopped, as the one who waits must get an answer.
        // Jobs tell their receivers apart by address, so this one has to live until then.
        let receiver = NSObject()
        return await withCheckedContinuation { waiting in
            read(item, for: receiver) { image in withExtendedLifetime(receiver) { waiting.resume(returning: image) } }
        }
    }

    func stop(_ item: MediaItem, for receiver: AnyObject) {
        guard let job = jobs[item.path] else { return }
        job.receivers[ObjectIdentifier(receiver)] = nil
        drop(item, ifUnwanted: job)
    }

    func prepare(_ item: MediaItem) {
        if ready(item) == nil { job(for: item).isAhead = true }
    }

    func stopPreparing(_ item: MediaItem) {
        guard let job = jobs[item.path] else { return }
        job.isAhead = false
        drop(item, ifUnwanted: job)
    }

    private func drop(_ item: MediaItem, ifUnwanted job: Job) {
        guard job.receivers.isEmpty, !job.isAhead else { return }
        job.operation?.cancel()
        jobs[item.path] = nil
    }

    private func job(for item: MediaItem) -> Job {
        if let job = jobs[item.path] { return job }
        let job = Job()
        jobs[item.path] = job
        let operation = BlockOperation { [weak self, media, files] in
            let image = Decoding.thumbnail(of: item, in: media, files: files)
            DispatchQueue.main.async {
                guard let self else { return }
                if let image { self.images.setObject(image, forKey: item.path as NSString, cost: image.bytesPerRow * image.height) }
                // A later job for the same photo is not this one's to finish.
                guard self.jobs[item.path] === job else { return }
                self.jobs[item.path] = nil
                for done in job.receivers.values { done(image) }
            }
        }
        job.operation = operation
        queue.addOperation(operation)
        return job
    }
}
