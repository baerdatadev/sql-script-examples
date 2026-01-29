/*
Title: Front Name Derivation (Mailing Personalization)
Purpose: Generate a “front name” for mailings (nickname-friendly) using iterative cleanup and pattern rules.
Context: Personalization requires better-than-first-name logic; outputs reviewed over time to refine rules.
Approach (high level): Standardize punctuation, strip titles/ordinals/numerics via regex, apply defaults and optional membership rules.
Key techniques showcased: String normalization; regex-driven cleanup; reusable utility function design.
Notes on sanitization: utils/CLR regex helper referenced; table/column names generalized.
*/


DROP FUNCTION [utils].[frontName]
GO

CREATE FUNCTION utils.frontName (@firstName varchar(100), @DefaultValue varchar(100) = 'Friend', @use_active_member bit = 0, @active_member_expiration date = '2000-01-01', @paidthroughField varchar(12) = '2014-01-01')
	RETURNS varchar(100)
AS
BEGIN
	/*
		NOTE:
		Details within this script have been adapted over several uses based on observed data.
		After running a mailing list through this function, take a DISTINCT on the generated front names to do a review.
		Look specifically at the "Default" value to see if a front-name should have been generated, then review the steps below for adjustments.
	*/
	DECLARE @frontName as varchar(100)

	--Replace and standardize punctuation for use later on.  
	SET @frontName = ltrim(rtrim(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(Replace(@firstName,'`',' '),'"',' '),'''',' '),'.',' '),'_',' '),')',' )'),'(','( '),'&',' & '),'/',' & '),'+',' & '),'@',' & '),' - ',' & '),' and ',' & '),' or ',' & ')));

	--Remove numbers, ordinals, prefixes and other titles
	SET @frontName = rtrim(ltrim(utils.RegexReplace('((\d+)(?:st|nd|rd|th))|([0-9])|(\b((LtCol)|(LtGen)|(LTC)|(LTG)|(MajGen)|(MG)|(Gen)|(Maj)|(Lt)|(Col)|(Capt(ain)?)|(CPT)|(CDR)|(ADM)|(Officer)|(Ms)|(Mrs)|(Mr)|(D(octo)?r)|(J(unio)?r)|(S(enio)?r)|(Rev(erend)?)|(Father))\b)',@frontName,' ',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))));

	--Remove duplicate spaces down to a single space
	--Regex options: IgnoreCase + IgnorePatternWhitespace
	SET @frontName = ltrim(rtrim(utils.RegexReplace('([ ]+)',@frontName,' ',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))

	--For AJ, RJ, TJ, DJ, look to see if the word occurs with a space in between and if so, remove the space. Only used when those are the only characters in the name, otherwise we couldn't be sure that it should have been this name.
	SET @frontName = CASE WHEN ltrim(rtrim(utils.RegexReplace('((?<=\b[ARTD])([ ])(?=[J]\b))|((?<=\b[J])([ ])(?=[D]\b))',@frontName,'',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0)))) = replace(@frontName,' ','') THEN replace(@frontName,' ','') ELSE @frontName END
	
	--Extract the name that is between paranthesis if the length of the string inside is greater than 2
	IF (charIndex(')',@frontName) - charIndex('(',@frontName)-1)>2
		SET @frontName = ltrim(rtrim(substring(@frontName,charIndex('(',@frontName),charIndex(')',@frontName) - charIndex('(',@frontName)-1)))
	
	--Extract just the first of the 2 names in the list when separated by &.  All other name separaters were changed to & in the first formula of the function.
	SET @frontName = ltrim(rtrim(CASE WHEN charIndex('&',@frontName)>1 THEN Left(@frontName,charIndex('&',@frontName)-1) ELSE @frontName END))

	--Remove any words or chracters that occur after an open (.  Assuming that it is a different name but no closing bracket was included and without this the ( would be removed and it would be combined into a single name
	SET @frontName = ltrim(rtrim(CASE WHEN charIndex('(',@frontName)>1 THEN Left(@frontName,charIndex('(',@frontName)-1) ELSE @frontName END))

	--If it starts or ends with a -, remove it.  Otherwise the - will be left.
	SET @frontName = ltrim(rtrim(utils.RegexReplace('(^([ -]+))|(([ -]+)$)',@frontName,'',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))
	
	--Remove any non alpha character or - from the string.  Leaving 1 because it was removed earlier and then left so the 2 characters names become 3 characters.
	SET  @frontName = ltrim(rtrim(utils.RegexReplace('([^A-z-])',@frontName,' ',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))
	
	--Set a 1 in front of valid 2 character names so it becomes a 3 character string
	SET @frontName = ltrim(rtrim(utils.RegexReplace('(\b)((AJ)|(RJ)|(TJ)|(DJ)|(JD)|(Ed)|(Ty)|(Jo)|(Al))(\b)',@frontName,'1$0',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))
	
	--Remove any single character
	IF @frontName LIKE '% _ %' OR @frontName LIKE '% _' OR @frontName LIKE '_ %'
		SET  @frontName = ltrim(rtrim(utils.RegexReplace('\b(?=\w)[A-z]\b(?!\w)',@frontName,' ',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))
	
	--Set the default value, using the paidthroughdate if set in the function
	IF Len(@frontName)<3
		SET @frontName = @DefaultValue
	
	--Remove the 1 added to the valid 2 letter names
	SET  @frontName = ltrim(rtrim(utils.RegexReplace('([1])',@frontName,'',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))
	
	--Set a small number of names to all caps, otherwise use the proper case function
	SET @frontName = CASE WHEN @frontName IN ('Aj','Tj','Rj','Jd','Dj') THEN UPPER(@frontName) ELSE ltrim(rtrim(utils.properCase(@frontName,NULL,NULL))) END

	--Remove double spaces
	SET @frontName = ltrim(rtrim(utils.RegexReplace('([ ]+)',@frontName,' ',utils.RegexOptionEnum(1,0,0,0,1,0,0,0,0))))

	RETURN @frontName
END