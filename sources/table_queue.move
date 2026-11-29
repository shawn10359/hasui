

module haedal::table_queue {

    use sui::table::{Self, Table};
    use sui::tx_context::TxContext;

    /// A FIFO queue.
    struct TableQueue<phantom Element: store> has store {
        /// The first index of the elements.
        head: u64,
        /// The last index of the elements.
        tail: u64,
        /// The contents of the table vector.
        contents: Table<u64, Element>,
    }

    const EIndexOutOfBound: u64 = 0;
    const ETableNonEmpty: u64 = 1;

    /// Create an empty TableQueue.
    public fun empty<Element: store>(ctx: &mut TxContext): TableQueue<Element> {
        TableQueue {
            head: 0,
            tail: 0,
            contents: table::new(ctx),
        }
    }

    /// Return the length of the TableQueue.
    public fun length<Element: store>(t: &TableQueue<Element>): u64 {
        table::length(&t.contents)
    }

    /// Return if the TableQueue is empty or not.
    public fun is_empty<Element: store>(t: &TableQueue<Element>): bool {
        table::is_empty(&t.contents)
    }

    /// Add element `e` to the tail of the TableQueue `t`.
    public fun push_back<Element: store>(t: &mut TableQueue<Element>, e: Element) {
        let key = t.tail;
        t.tail = t.tail + 1;
        table::add(&mut t.contents, key, e);
    }

    /// Acquire an immutable reference to the first element of the TableQueue `t`.
    /// Aborts if `t` is empty.
    public fun borrow_front<Element: store>(t: &TableQueue<Element>): &Element {
        assert!(length(t) > 0, EIndexOutOfBound);
        table::borrow(&t.contents, t.head)
    }

    /// Acquire an mutable reference to the first element of the TableQueue `t`.
    /// Aborts if `t` is empty.
    public fun borrow_front_mut<Element: store>(t: &mut TableQueue<Element>): &mut Element {
        assert!(length(t) > 0, EIndexOutOfBound);
        table::borrow_mut(&mut t.contents, t.head)
    }

    /// Pop an element from the front of TableQueue `t`.
    /// Aborts if `t` is empty.
    public fun pop_front<Element: store>(t: &mut TableQueue<Element>): Element {
        let length = length(t);
        assert!(length > 0, EIndexOutOfBound);
        let key = t.head;
        t.head = t.head + 1;
        table::remove(&mut t.contents, key)
    }

    /// Destroy the TableQueue `t`.
    /// Aborts if `t` is not empty.
    public fun destroy_empty<Element: store>(t: TableQueue<Element>) {
        assert!(length(&t) == 0, ETableNonEmpty);
        let TableQueue { head:_, tail:_, contents } = t;
        table::destroy_empty(contents);
    }

    public fun head<Element: store>(t: &TableQueue<Element>): u64 {
        assert!(length(t) > 0, EIndexOutOfBound);
        t.head
    }
    
    public fun tail<Element: store>(t: &TableQueue<Element>): u64 {
        assert!(length(t) > 0, EIndexOutOfBound);
        t.tail
    }

    /// Acquire an immutable reference to the element of the TableQueue `t`.
    /// Aborts if `t` is empty.
    public fun borrow<Element: store>(t: &TableQueue<Element>, k: u64): &Element {
        assert!(length(t) > 0, EIndexOutOfBound);
        assert!(k >= t.head && k < t.tail, EIndexOutOfBound);
        table::borrow(&t.contents, k)
    }

    /// Acquire an mutable reference to the element of the TableQueue `t`.
    /// Aborts if `t` is empty.
    public fun borrow_mut<Element: store>(t: &mut TableQueue<Element>, k: u64): &mut Element {
        assert!(length(t) > 0, EIndexOutOfBound);
        assert!(k >= t.head && k < t.tail, EIndexOutOfBound);
        table::borrow_mut(&mut t.contents, k)
    }
}
