#!/usr/bin/env node
import { main } from "../src/cli.mjs";

main(process.argv.slice(2)).catch(error => {
	console.error(`错误：${error?.message ?? error}`);
	process.exitCode = 1;
});
