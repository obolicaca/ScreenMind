import AIEngine
import Foundation
import Testing

@Suite("AITaskQueue FIFO, Steering & Edit Pop")
struct AITaskQueueTests {
    @Test("Enqueues trimmed tasks in FIFO order and ignores empty prompts")
    func enqueuesAndDequeuesFIFO() {
        var queue = AITaskQueue()
        #expect(queue.isEmpty)
        #expect(queue.enqueue(prompt: "   \n ") == nil)
        #expect(queue.isEmpty)

        let first = queue.enqueue(prompt: "  总结核心要点  ", clipboardSnippetTexts: ["snippet A"])
        let second = queue.enqueue(prompt: "翻译成英文\n保留术语")
        let third = queue.enqueue(prompt: "生成单元测试")

        #expect(queue.count == 3)
        #expect(first?.prompt == "总结核心要点")
        #expect(first?.attachmentCount == 1)
        #expect(second?.singleLinePreview == "翻译成英文 保留术语")

        #expect(queue.dequeueNext()?.id == first?.id)
        #expect(queue.dequeueNext()?.id == second?.id)
        #expect(queue.dequeueNext()?.id == third?.id)
        #expect(queue.dequeueNext() == nil)
        #expect(queue.isEmpty)
    }

    @Test("Steer extracts any queued task immediately while preserving remaining order")
    func steerExtractsTargetAndPreservesRemainingOrder() {
        var queue = AITaskQueue()
        let t1 = queue.enqueue(prompt: "任务 1")!
        let t2 = queue.enqueue(prompt: "任务 2（紧急引导）")!
        let t3 = queue.enqueue(prompt: "任务 3")!

        let steered = queue.steer(id: t2.id)
        #expect(steered?.id == t2.id)
        #expect(queue.items.map(\.id) == [t1.id, t3.id])

        // Steering a non-existent ID is a safe no-op
        #expect(queue.steer(id: UUID()) == nil)
        #expect(queue.count == 2)
    }

    @Test("Remove pops task for editing and moveToFront reorders safely")
    func removeAndMoveToFront() {
        var queue = AITaskQueue()
        let t1 = queue.enqueue(prompt: "一")!
        let t2 = queue.enqueue(prompt: "二")!
        let t3 = queue.enqueue(prompt: "三")!

        queue.moveToFront(id: t3.id)
        #expect(queue.items.map(\.id) == [t3.id, t1.id, t2.id])

        let popped = queue.remove(id: t1.id)
        #expect(popped?.prompt == "一")
        #expect(queue.items.map(\.id) == [t3.id, t2.id])

        queue.clear()
        #expect(queue.isEmpty)
    }
}
