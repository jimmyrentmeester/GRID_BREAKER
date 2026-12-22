import kotlin.system.exitProcess

fun main(args: Array<String>) {
    when (args.firstOrNull()) {
        "check" -> exitProcess(if (runChecks(args[1])) 0 else 1)
        else -> println("check <repository>")
    }
}
