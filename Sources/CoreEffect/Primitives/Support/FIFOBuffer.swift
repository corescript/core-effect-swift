/// A first-in, first-out buffer whose front removals take amortized constant time.
struct FIFOBuffer<Element> {
    private var storage: [Element] = []
    private var head = 0

    var count: Int { storage.count - head }
    var isEmpty: Bool { head == storage.count }
    var first: Element? { isEmpty ? nil : storage[head] }

    /// The element `offset` places from the front.
    subscript(offset: Int) -> Element {
        get { storage[head + offset] }
        set { storage[head + offset] = newValue }
    }

    mutating func append(_ element: Element) {
        storage.append(element)
    }

    mutating func append(contentsOf elements: some Sequence<Element>) {
        storage.append(contentsOf: elements)
    }

    /// Puts `elements` back in front, in order, ahead of everything buffered.
    mutating func prepend(contentsOf elements: [Element]) {
        guard !elements.isEmpty else { return }
        if head >= elements.count {
            head -= elements.count
            storage.replaceSubrange(head..<head + elements.count, with: elements)
        } else {
            storage = elements + storage[head...]
            head = 0
        }
    }

    mutating func removeFirst() -> Element? {
        guard !isEmpty else { return nil }
        defer { advance(by: 1) }
        return storage[head]
    }

    /// Removes and returns the first `count` elements, or all of them when fewer are buffered.
    mutating func removeFirst(_ count: Int) -> [Element] {
        let taken = Array(storage[head..<head + Swift.min(count, self.count)])
        advance(by: taken.count)
        return taken
    }

    mutating func removeAll() -> [Element] {
        removeFirst(count)
    }

    private mutating func advance(by count: Int) {
        head += count
        if head == storage.count {
            storage.removeAll(keepingCapacity: true)
            head = 0
        } else if head >= 64, head * 2 >= storage.count {
            storage.removeFirst(head)
            head = 0
        }
    }
}
