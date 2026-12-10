namespace DataDrip.Core;

/// Identifies credentials rejected by the database without exposing a particular driver's exception types.
public sealed class DatabaseAuthenticationException(string message, Exception innerException) : Exception(message, innerException);
