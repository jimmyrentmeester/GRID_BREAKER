import kotlin.system.exitProcess

fun main(args: Array<String>) {
    when (args.firstOrNull()) {
        "check" -> exitProcess(if (runChecks(args[1])) 0 else 1)
        "frames" -> writeFrames(args[1], args[2])
        "listen" -> exitProcess(if (listen(args[1], args.getOrNull(2))) 0 else 1)
        "shots" -> takeShots(args[1], args[2], args.getOrNull(3))
        else -> println("check <repository>")
    }
}
