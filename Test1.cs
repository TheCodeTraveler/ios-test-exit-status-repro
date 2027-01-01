namespace Repro;

[TestClass]
public sealed class Test1
{
	[TestMethod]
	public void A_Passes() { }

#if Crash || Exit
	[TestMethod]
	[DoNotParallelize]
	public async Task B_EndsTheApp()
	{
		await Task.Delay(1000);
#if Crash
		Environment.FailFast("The app crashes.");
#else
		Environment.Exit(3);
#endif
	}
#endif

#if Fail || Crash || Exit
	[TestMethod]
	[DoNotParallelize]
	public void C_Fails() => Assert.Fail("This test must not be lost.");
#endif
}
