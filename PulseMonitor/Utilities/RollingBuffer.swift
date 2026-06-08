import Foundation

struct RollingBuffer<Element> {
    let capacity: Int
    private(set) var values: [Element]

    init(capacity: Int, seed: [Element] = []) {
        self.capacity = max(1, capacity)
        self.values = Array(seed.suffix(max(1, capacity)))
    }

    mutating func append(_ element: Element) {
        values.append(element)
        if values.count > capacity {
            values.removeFirst(values.count - capacity)
        }
    }

    mutating func clear() {
        values.removeAll(keepingCapacity: true)
    }
}
