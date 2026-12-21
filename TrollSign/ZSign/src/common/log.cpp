#include "log.h"


int ZLog::g_nLogLevel = ZLog::E_INFO;
bool ZLog::g_bCapturingErrors = false;
string ZLog::g_strCapturedErrors;
mutex ZLog::g_captureMutex;

void ZLog::BeginErrorCapture()
{
	lock_guard<mutex> lock(g_captureMutex);
	g_strCapturedErrors.clear();
	g_bCapturingErrors = true;
}

string ZLog::EndErrorCapture()
{
	lock_guard<mutex> lock(g_captureMutex);
	g_bCapturingErrors = false;
	string result = g_strCapturedErrors;
	g_strCapturedErrors.clear();
	return result;
}

void ZLog::_Print(const char* szLog, int nColor)
{
	if (g_nLogLevel <= E_NONE) {
		return;
	}

#ifdef _WIN32

	string strLog = szLog;
	HANDLE hConsole = ::GetStdHandle(STD_OUTPUT_HANDLE);
	if (nColor > 0) {
		::SetConsoleTextAttribute(hConsole, nColor);
	}
	::WriteFile(hConsole, strLog.data(), (DWORD)strLog.size(), NULL, NULL);
	if (nColor > 0) {
		::SetConsoleTextAttribute(hConsole, 7);
	}

#else

	const char* szColor = NULL;
	switch (nColor) {
		case 6:
			szColor = "\033[33m";
			break;
		case 10:
			szColor = "\033[32m";
			break;
		case 12: 
			szColor = "\033[31m";
			break;
		default:
			break;
	}

	if (NULL != szColor) {
		write(STDOUT_FILENO, szColor, strlen(szColor));
	}
	write(STDOUT_FILENO, szLog, strlen(szLog));
	if (NULL != szColor) {
		write(STDOUT_FILENO, "\033[0m", 4);
	}
	
#endif
}

void ZLog::Print(int nLevel, const char* szLog)
{
	if (g_nLogLevel >= nLevel) {
		_Print(szLog);
	}
}

void ZLog::PrintV(int nLevel, const char* szFormat, ...)
{
	if (g_nLogLevel >= nLevel) {
		FORMAT_V(szFormat, szLog);
		_Print(szLog);
	}
}

bool ZLog::Error(const char* szLog)
{
	{
		lock_guard<mutex> lock(g_captureMutex);
		if (g_bCapturingErrors && szLog != NULL) {
			g_strCapturedErrors.append(szLog);
		}
	}
	_Print(szLog, 12);
	return false;
}

bool ZLog::ErrorV(const char* szFormat, ...)
{
	FORMAT_V(szFormat, szLog);
	{
		lock_guard<mutex> lock(g_captureMutex);
		if (g_bCapturingErrors) {
			g_strCapturedErrors.append(szLog);
		}
	}
	_Print(szLog, 12);
	return false;
}

bool ZLog::Success(const char* szLog)
{
	_Print(szLog, 10);
	return true;
}

bool ZLog::SuccessV(const char* szFormat, ...)
{
	FORMAT_V(szFormat, szLog);
	_Print(szLog, 10);
	return true;
}

bool ZLog::PrintResult(bool bSuccess, const char* szLog)
{
	return bSuccess ? Success(szLog) : Error(szLog);
}

bool ZLog::PrintResultV(bool bSuccess, const char* szFormat, ...)
{
	FORMAT_V(szFormat, szLog);
	return bSuccess ? Success(szLog) : Error(szLog);
}

bool ZLog::Warn(const char* szLog)
{
	_Print(szLog, 6);
	return false;
}

bool ZLog::WarnV(const char* szFormat, ...)
{
	FORMAT_V(szFormat, szLog);
	_Print(szLog, 6);
	return false;
}

void ZLog::Print(const char* szLog)
{
	if (g_nLogLevel >= E_INFO) {
		_Print(szLog);
	}
}

void ZLog::PrintV(const char* szFormat, ...)
{
	if (g_nLogLevel >= E_INFO) {
		FORMAT_V(szFormat, szLog);
		_Print(szLog);
	}
}

void ZLog::Debug(const char* szLog)
{
	if (g_nLogLevel >= E_DEBUG) {
		_Print(szLog);
	}
}

void ZLog::DebugV(const char* szFormat, ...)
{
	if (g_nLogLevel >= E_DEBUG) {
		FORMAT_V(szFormat, szLog);
		_Print(szLog);
	}
}
